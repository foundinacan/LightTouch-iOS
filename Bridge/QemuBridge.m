#import "QemuBridge.h"
#import <dlfcn.h>

#ifndef QEMU_IOS_LINKED
#define QEMU_IOS_LINKED 0
#endif

// csops() declaration for checking CS_DEBUGGED (JIT active) on iOS
#define CS_OPS_STATUS 0
#define CS_DEBUGGED 0x10000000
extern int csops(pid_t pid, unsigned int ops, void *useraddr, size_t usersize);

#if QEMU_IOS_LINKED
// Declarations for libqemu-ios.a C entry points
extern int qemu_ios_main(int argc, char **argv);
extern void qemu_ios_stop(void);
extern void qemu_ios_reset(void);
extern void qemu_ios_touch(float x, float y, int is_down);
extern void qemu_ios_key(int keycode, int is_down);
#endif

typedef NS_ENUM(NSInteger, QemuVMState) {
    QemuVMStateStopped = 0,
    QemuVMStateRunning,
    QemuVMStatePaused
};

@interface QemuBridge ()
@property (nonatomic, assign, readwrite) BOOL isRunning;
@property (nonatomic, assign, readwrite) BOOL networkEnabled;
@property (nonatomic, assign, readwrite) NSInteger framebufferWidth;
@property (nonatomic, assign, readwrite) NSInteger framebufferHeight;
@property (nonatomic, assign) QemuVMState vmState;
@property (nonatomic, assign) BOOL fallbackTimerSuspended;
@property (nonatomic, strong) dispatch_queue_t stateQueue;
@property (nonatomic, strong, nullable) dispatch_source_t fallbackTimer;
@property (nonatomic, strong, nullable) NSData *lastFramebufferData;
@end

@implementation QemuBridge

+ (QemuBridge *)shared {
    static QemuBridge *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[QemuBridge alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _stateQueue = dispatch_queue_create("com.lighttouch.ios.qemubridge.state", DISPATCH_QUEUE_SERIAL);
        _vmState = QemuVMStateStopped;
    }
    return self;
}

- (BOOL)isQemuLinked {
#if QEMU_IOS_LINKED
    return YES;
#else
    return NO;
#endif
}

- (BOOL)isJITEnabled {
    int flags = 0;
    if (csops(getpid(), CS_OPS_STATUS, &flags, sizeof(flags)) == 0) {
        return (flags & CS_DEBUGGED) != 0;
    }
    return NO;
}

- (void)emitLog:(NSString *)line {
    QemuConsoleLogCallback cb = self.onConsoleLog;
    if (!cb || !line) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        cb(line);
    });
}

- (void)emitStateChange:(BOOL)running message:(nullable NSString *)message {
    QemuStateCallback cb = self.onStateChange;
    if (!cb) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        cb(running, message);
    });
}

- (BOOL)startVMWithIPSWPath:(NSString *)ipswPath
                deviceModel:(NSString *)deviceModel
                      width:(NSInteger)width
                     height:(NSInteger)height
                      error:(NSError * _Nullable * _Nullable)error {
    return [self startVMWithIPSWPath:ipswPath
                         deviceModel:deviceModel
                               width:width
                              height:height
                      networkEnabled:YES
                            bootArgs:nil
                               error:error];
}

- (BOOL)startVMWithIPSWPath:(NSString *)ipswPath
                deviceModel:(NSString *)deviceModel
                      width:(NSInteger)width
                     height:(NSInteger)height
             networkEnabled:(BOOL)networkEnabled
                   bootArgs:(nullable NSString *)bootArgs
                      error:(NSError * _Nullable * _Nullable)error {
    if (ipswPath.length == 0 || deviceModel.length == 0) {
        if (error) {
            *error = [NSError errorWithDomain:@"com.lighttouch.ios"
                                         code:400
                                     userInfo:@{NSLocalizedDescriptionKey: @"IPSW path and device model must not be empty"}];
        }
        return NO;
    }

    __block BOOL alreadyActive = NO;
    __block NSInteger resolvedWidth = 0;
    __block NSInteger resolvedHeight = 0;

    dispatch_sync(self.stateQueue, ^{
        if (self.vmState != QemuVMStateStopped) {
            alreadyActive = YES;
            return;
        }
        self.framebufferWidth = width > 0 ? width : 320;
        self.framebufferHeight = height > 0 ? height : 480;
        resolvedWidth = self.framebufferWidth;
        resolvedHeight = self.framebufferHeight;
        self.networkEnabled = networkEnabled;
        self.vmState = QemuVMStateRunning;
        self.isRunning = YES;
    });

    if (alreadyActive) {
        return YES;
    }

    [self emitLog:[NSString stringWithFormat:@"[QemuBridge] Starting %@ (%ldx%ld), SLiRP=%@",
                   deviceModel, (long)resolvedWidth, (long)resolvedHeight,
                   networkEnabled ? @"ON" : @"OFF"]];

#if QEMU_IOS_LINKED
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableArray<NSString *> *args = [NSMutableArray arrayWithObjects:
            @"qemu-ios",
            @"-M", deviceModel,
            @"-ipsw", ipswPath,
            nil];
        if (networkEnabled) {
            [args addObjectsFromArray:@[@"-netdev", @"user,id=net0", @"-device", @"usb-net,netdev=net0"]];
        } else {
            [args addObjectsFromArray:@[@"-nic", @"none"]];
        }
        if (bootArgs.length > 0) {
            [args addObjectsFromArray:@[@"-append", bootArgs]];
        }

        int argc = (int)args.count;
        char **argv = (char **)calloc((size_t)(argc + 1), sizeof(char *));
        if (argv) {
            BOOL allocFailed = NO;
            for (int i = 0; i < argc; i++) {
                const char *utf8 = [args[i] UTF8String];
                argv[i] = utf8 ? strdup(utf8) : NULL;
                if (!argv[i]) {
                    allocFailed = YES;
                    break;
                }
            }
            if (!allocFailed) {
                qemu_ios_main(argc, argv);
            }
            for (int i = 0; i < argc; i++) {
                free(argv[i]);
            }
            free(argv);
        }

        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) return;
        dispatch_sync(strongSelf.stateQueue, ^{
            strongSelf.vmState = QemuVMStateStopped;
            strongSelf.isRunning = NO;
        });
        [strongSelf emitStateChange:NO message:@"VM exited"];
    });
    [self emitStateChange:YES message:@"Running (qemu-ios)"];
#else
    dispatch_queue_t q = dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0);
    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, q);
    dispatch_source_set_timer(timer, DISPATCH_TIME_NOW, NSEC_PER_SEC / 15, NSEC_PER_MSEC * 10);
    __block uint8_t tick = 0;
    __weak typeof(self) weakSelf = self;
    dispatch_source_set_event_handler(timer, ^{
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) return;

        __block BOOL shouldRender = NO;
        dispatch_sync(strongSelf.stateQueue, ^{
            shouldRender = (strongSelf.vmState == QemuVMStateRunning);
        });
        if (!shouldRender) return;

        NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(resolvedWidth * resolvedHeight * 4)];
        uint8_t *bytes = (uint8_t *)rgba.mutableBytes;
        for (NSInteger y = 0; y < resolvedHeight; y++) {
            for (NSInteger x = 0; x < resolvedWidth; x++) {
                NSInteger idx = (y * resolvedWidth + x) * 4;
                bytes[idx + 0] = 18;
                bytes[idx + 1] = 20;
                bytes[idx + 2] = (uint8_t)(28 + ((x + y + tick) % 24));
                bytes[idx + 3] = 255;
            }
        }
        tick += 2;
        dispatch_sync(strongSelf.stateQueue, ^{
            strongSelf.lastFramebufferData = rgba;
        });

        QemuFramebufferCallback fbCb = strongSelf.onFramebufferUpdate;
        if (fbCb) {
            dispatch_async(dispatch_get_main_queue(), ^{
                fbCb(rgba, resolvedWidth, resolvedHeight);
            });
        }
    });

    dispatch_sync(self.stateQueue, ^{
        self.fallbackTimer = timer;
        self.fallbackTimerSuspended = NO;
    });
    dispatch_resume(timer);
    [self emitStateChange:YES message:@"Stub mode (libqemu-ios.a not linked)"];
#endif
    return YES;
}

- (BOOL)installIPA:(NSString *)ipaPath
              toVM:(NSString *)vmID
             error:(NSError * _Nullable * _Nullable)error {
    if (ipaPath.length == 0 || vmID.length == 0) {
        if (error) {
            *error = [NSError errorWithDomain:@"com.lighttouch.ios"
                                         code:400
                                     userInfo:@{NSLocalizedDescriptionKey: @"IPA path and VM ID must not be empty"}];
        }
        return NO;
    }

    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:ipaPath]) {
        if (error) {
            *error = [NSError errorWithDomain:@"com.lighttouch.ios"
                                         code:404
                                     userInfo:@{NSLocalizedDescriptionKey: @"IPA file not found"}];
        }
        return NO;
    }

    NSURL *docsURL = [fm URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    if (!docsURL) {
        if (error) {
            *error = [NSError errorWithDomain:@"com.lighttouch.ios"
                                         code:500
                                     userInfo:@{NSLocalizedDescriptionKey: @"Documents directory unavailable"}];
        }
        return NO;
    }

    NSURL *vmAppsDir = [[docsURL URLByAppendingPathComponent:@"VMs" isDirectory:YES]
                        URLByAppendingPathComponent:[NSString stringWithFormat:@"%@/Apps", vmID] isDirectory:YES];
    if (![fm createDirectoryAtURL:vmAppsDir withIntermediateDirectories:YES attributes:nil error:error]) {
        return NO;
    }

    NSURL *destURL = [vmAppsDir URLByAppendingPathComponent:ipaPath.lastPathComponent];
    if ([fm fileExistsAtPath:destURL.path]) {
        [fm removeItemAtURL:destURL error:nil];
    }
    BOOL copied = [fm copyItemAtPath:ipaPath toPath:destURL.path error:error];
    if (copied) {
        [self emitLog:[NSString stringWithFormat:@"[QemuBridge] Staged %@ -> VM %@", ipaPath.lastPathComponent, vmID]];
    }
    return copied;
}

- (nullable UIImage *)captureScreenshot {
    __block NSData *data = nil;
    __block NSInteger w = 0;
    __block NSInteger h = 0;
    dispatch_sync(self.stateQueue, ^{
        data = self.lastFramebufferData;
        w = self.framebufferWidth;
        h = self.framebufferHeight;
    });

    if (!data || w <= 0 || h <= 0 || data.length < (NSUInteger)(w * h * 4)) {
        return nil;
    }

    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)data);
    UIImage *image = nil;
    if (colorSpace && provider) {
        CGImageRef cgImage = CGImageCreate((size_t)w,
                                           (size_t)h,
                                           8,
                                           32,
                                           (size_t)(w * 4),
                                           colorSpace,
                                           kCGBitmapByteOrderDefault | kCGImageAlphaPremultipliedLast,
                                           provider,
                                           NULL,
                                           false,
                                           kCGRenderingIntentDefault);
        if (cgImage) {
            image = [UIImage imageWithCGImage:cgImage];
            CGImageRelease(cgImage);
        }
    }
    if (provider) CGDataProviderRelease(provider);
    if (colorSpace) CGColorSpaceRelease(colorSpace);
    return image;
}

- (void)pauseVM {
    __block BOOL didPause = NO;
    dispatch_sync(self.stateQueue, ^{
        if (self.vmState != QemuVMStateRunning) return;
        self.vmState = QemuVMStatePaused;
        if (self.fallbackTimer && !self.fallbackTimerSuspended) {
            dispatch_suspend(self.fallbackTimer);
            self.fallbackTimerSuspended = YES;
        }
        didPause = YES;
    });

    if (!didPause) return;
    [self emitLog:@"[QemuBridge] VM paused"];
    [self emitStateChange:YES message:@"Paused"];
}

- (void)resumeVM {
    __block BOOL didResume = NO;
    dispatch_sync(self.stateQueue, ^{
        if (self.vmState != QemuVMStatePaused) return;
        self.vmState = QemuVMStateRunning;
        if (self.fallbackTimer && self.fallbackTimerSuspended) {
            dispatch_resume(self.fallbackTimer);
            self.fallbackTimerSuspended = NO;
        }
        didResume = YES;
    });

    if (!didResume) return;
    [self emitLog:@"[QemuBridge] VM resumed"];
    [self emitStateChange:YES message:@"Resumed"];
}

- (void)stopVM {
    __block BOOL didStop = NO;
    dispatch_sync(self.stateQueue, ^{
        if (self.vmState == QemuVMStateStopped) return;
        self.vmState = QemuVMStateStopped;
        self.isRunning = NO;
        if (self.fallbackTimer) {
            if (self.fallbackTimerSuspended) {
                dispatch_resume(self.fallbackTimer);
                self.fallbackTimerSuspended = NO;
            }
            dispatch_source_cancel(self.fallbackTimer);
            self.fallbackTimer = nil;
        }
        self.lastFramebufferData = nil;
        didStop = YES;
    });

    if (!didStop) return;
#if QEMU_IOS_LINKED
    qemu_ios_stop();
#endif
    [self emitLog:@"[QemuBridge] VM stopped"];
    [self emitStateChange:NO message:@"Stopped"];
}

- (void)resetVM {
    __block BOOL canReset = NO;
    dispatch_sync(self.stateQueue, ^{
        canReset = (self.vmState != QemuVMStateStopped);
    });
    if (!canReset) return;
    [self emitLog:@"[QemuBridge] VM reset"];
#if QEMU_IOS_LINKED
    qemu_ios_reset();
#endif
}

- (void)sendTouchAtX:(CGFloat)x y:(CGFloat)y isDown:(BOOL)isDown {
    __block BOOL active = NO;
    dispatch_sync(self.stateQueue, ^{
        active = (self.vmState == QemuVMStateRunning);
    });
    if (!active) return;
#if QEMU_IOS_LINKED
    qemu_ios_touch((float)x, (float)y, isDown ? 1 : 0);
#else
    (void)x; (void)y; (void)isDown;
#endif
}

- (void)pressHomeButton:(BOOL)isDown {
    __block BOOL active = NO;
    dispatch_sync(self.stateQueue, ^{
        active = (self.vmState == QemuVMStateRunning);
    });
    if (!active) return;
#if QEMU_IOS_LINKED
    qemu_ios_key(0x01, isDown ? 1 : 0);
#else
    (void)isDown;
#endif
}

- (void)pressPowerButton:(BOOL)isDown {
    __block BOOL active = NO;
    dispatch_sync(self.stateQueue, ^{
        active = (self.vmState == QemuVMStateRunning);
    });
    if (!active) return;
#if QEMU_IOS_LINKED
    qemu_ios_key(0x02, isDown ? 1 : 0);
#else
    (void)isDown;
#endif
}

- (void)pressVolumeUp:(BOOL)isUp isDown:(BOOL)isDown {
    __block BOOL active = NO;
    dispatch_sync(self.stateQueue, ^{
        active = (self.vmState == QemuVMStateRunning);
    });
    if (!active) return;
#if QEMU_IOS_LINKED
    qemu_ios_key(isUp ? 0x03 : 0x04, isDown ? 1 : 0);
#else
    (void)isUp; (void)isDown;
#endif
}

@end
