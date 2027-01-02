#import "QemuBridge.h"
#import <dlfcn.h>
#import <math.h>
#import <stdatomic.h>
#import <stdint.h>
#import <stdlib.h>
#import <string.h>
#import <unistd.h>

// csops() declaration for checking CS_DEBUGGED (JIT active) on iOS
#define CS_OPS_STATUS 0
#define CS_DEBUGGED 0x10000000
extern int csops(pid_t pid, unsigned int ops, void *useraddr, size_t usersize);

#pragma mark - qemu-ios iOS ABI (contrib/ios-app/qemu-ios-ui.h)

typedef int (*qemu_main_fn)(int argc, char **argv);
typedef void (*qemu_frame_cb_fn)(void *opaque);
typedef void (*qemu_attach_fn)(qemu_frame_cb_fn cb, void *opaque);
typedef bool (*qemu_frame_fn)(const void **pixels, int *width, int *height, uint64_t *serial);
typedef void (*qemu_touch_fn)(int slot, int phase, double nx, double ny);
typedef void (*qemu_button_fn)(int button, bool down);
typedef void (*qemu_set_bool_fn)(bool value);
typedef bool (*qemu_get_bool_fn)(void);
typedef void (*qemu_void_fn)(void);
typedef const char *(*qemu_get_string_fn)(void);

static void *sQemuHandle = NULL;
static BOOL sQemuMainStarted = NO;
static BOOL sMainStartedWithJIT = NO;

static qemu_main_fn sMainFn = NULL;
static qemu_attach_fn sAttachFn = NULL;
static qemu_frame_fn sFrameFn = NULL;
static qemu_touch_fn sTouchFn = NULL;
static qemu_button_fn sButtonFn = NULL;
static qemu_set_bool_fn sForegroundFn = NULL;
static qemu_get_bool_fn sReadyFn = NULL;
static qemu_get_bool_fn sStorageFailedFn = NULL;
static qemu_get_bool_fn sShutdownConfirmedFn = NULL;
static qemu_void_fn sPauseFn = NULL;
static qemu_void_fn sResumeFn = NULL;
static qemu_void_fn sQuitFn = NULL;
static qemu_void_fn sResetFn = NULL;
static qemu_get_string_fn sBuildIDFn = NULL;

@interface QemuBridge ()
@property (nonatomic, assign, readwrite) BOOL isRunning;
@property (nonatomic, assign, readwrite) BOOL networkEnabled;
@property (nonatomic, assign, readwrite) NSInteger framebufferWidth;
@property (nonatomic, assign, readwrite) NSInteger framebufferHeight;
@property (nonatomic, assign) QemuVMState vmState;
@property (nonatomic, strong) dispatch_queue_t stateQueue;
@property (nonatomic, strong) dispatch_queue_t frameQueue;
@property (nonatomic, strong, nullable) dispatch_source_t frameTimer;
@property (nonatomic, strong, nullable) NSData *lastFramebufferData;
@property (nonatomic, copy, nullable) NSArray<NSString *> *qemuArguments;
@property (nonatomic, copy, nullable) NSDictionary<NSString *, NSString *> *qemuEnvironment;
@property (nonatomic, strong, nullable) NSThread *qemuThread;
@property (atomic, assign) BOOL framePending;
@property (nonatomic, assign) uint64_t lastSerial;
@property (nonatomic, assign) BOOL touchDown;
@property (nonatomic, assign) BOOL backgroundPaused;
@property (nonatomic, assign) BOOL loggedReady;
@property (nonatomic, assign) BOOL loggedStorageFailure;
@property (nonatomic, assign) BOOL loggedGuestShutdown;
@property (nonatomic, assign) BOOL observersInstalled;
@property (atomic, assign) BOOL pendingQuit;
@end

static void ltQemuFrameNotify(void *opaque) {
    if (!opaque) return;
    QemuBridge *bridge = (__bridge QemuBridge *)opaque;
    bridge.framePending = YES;
}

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
        _frameQueue = dispatch_queue_create("com.lighttouch.ios.qemubridge.frames", DISPATCH_QUEUE_SERIAL);
        _vmState = QemuVMStateStopped;
        _lastSerial = UINT64_MAX;
    }
    return self;
}

- (QemuVMState)state {
    __block QemuVMState current;
    dispatch_sync(self.stateQueue, ^{
        current = self.vmState;
    });
    return current;
}

- (NSString *)engineDirectory {
    NSString *frameworks = [[NSBundle mainBundle] privateFrameworksPath];
    if (frameworks.length > 0) return frameworks;
    return [[[NSBundle mainBundle] bundlePath] stringByAppendingPathComponent:@"Frameworks"];
}

- (NSString *)pathForBackend:(NSString *)backend {
    return [[self engineDirectory] stringByAppendingPathComponent:
            [NSString stringWithFormat:@"libqemu-arm-%@.dylib", backend]];
}

- (BOOL)isQemuLinked {
    if (sQemuHandle != NULL) return YES;
    NSFileManager *fm = [NSFileManager defaultManager];
    return [fm fileExistsAtPath:[self pathForBackend:@"interp"]] ||
           [fm fileExistsAtPath:[self pathForBackend:@"jit"]];
}

- (BOOL)isJITEnabled {
    int flags = 0;
    if (csops(getpid(), CS_OPS_STATUS, &flags, sizeof(flags)) == 0) {
        return (flags & CS_DEBUGGED) != 0;
    }
    return NO;
}

- (BOOL)willUseJIT {
    // The JIT TCG dylib requires a debugger-blessed JIT mapping on iOS 26+.
    // CS_DEBUGGED alone is not enough to make qemu-ios's TCG JIT safe here,
    // and a bad JIT startup exits the whole host process. Default to the TCI
    // interpreter, which is slower but stable and works without JIT.
    if (sQemuHandle != NULL) return sMainStartedWithJIT;
    return NO;
}

- (BOOL)hasStartedEngine {
    @synchronized(self) {
        return sQemuMainStarted;
    }
}

- (NSString *)engineBackendDescription {
    if (sQemuHandle != NULL) return sMainStartedWithJIT ? @"jit" : @"interp";
    return [self willUseJIT] ? @"jit" : @"interp";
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

- (void)setStatusMessage:(nullable NSString *)message {
    [self emitStateChange:self.isRunning message:message];
}

#pragma mark - dlopen

- (BOOL)loadEngineWithError:(NSError **)error {
    if (sQemuHandle != NULL) return YES;
    NSFileManager *fm = [NSFileManager defaultManager];
    // Prefer the TCI interpreter for stability. The JIT dylib can abort the
    // whole process on iOS 26+ when JIT pages are not debugger-blessed.
    BOOL preferJIT = [self willUseJIT];
    NSArray<NSString *> *candidates = preferJIT ? @[@"jit", @"interp"] : @[@"interp"];
    NSString *loadedPath = nil;
    BOOL loadedJIT = NO;
    for (NSString *backend in candidates) {
        NSString *path = [self pathForBackend:backend];
        if (![fm fileExistsAtPath:path]) continue;
        void *handle = dlopen(path.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
        if (!handle) {
            [self emitLog:[NSString stringWithFormat:@"[engine] dlopen %@ failed: %s", backend, dlerror()]];
            continue;
        }
        sQemuHandle = handle;
        loadedPath = path;
        loadedJIT = [backend isEqualToString:@"jit"];
        break;
    }
    if (!sQemuHandle) {
        NSString *msg = @"No embedded qemu-ios dylib (libqemu-arm-interp.dylib / libqemu-arm-jit.dylib) found in Frameworks.";
        if (error) {
            *error = [NSError errorWithDomain:@"com.lighttouch.ios"
                                         code:501
                                     userInfo:@{NSLocalizedDescriptionKey: msg}];
        }
        return NO;
    }

    sMainStartedWithJIT = loadedJIT;
    sMainFn = (qemu_main_fn)dlsym(sQemuHandle, "qemu_ios_main");
    sAttachFn = (qemu_attach_fn)dlsym(sQemuHandle, "qemu_ios_ui_attach");
    sFrameFn = (qemu_frame_fn)dlsym(sQemuHandle, "qemu_ios_ui_frame");
    sTouchFn = (qemu_touch_fn)dlsym(sQemuHandle, "qemu_ios_ui_touch");
    sButtonFn = (qemu_button_fn)dlsym(sQemuHandle, "qemu_ios_ui_button");
    sForegroundFn = (qemu_set_bool_fn)dlsym(sQemuHandle, "qemu_ios_set_foreground");
    sReadyFn = (qemu_get_bool_fn)dlsym(sQemuHandle, "qemu_ios_ui_ready");
    sStorageFailedFn = (qemu_get_bool_fn)dlsym(sQemuHandle, "qemu_ios_ui_storage_failed");
    sShutdownConfirmedFn = (qemu_get_bool_fn)dlsym(sQemuHandle, "qemu_ios_ui_guest_shutdown_confirmed");
    sPauseFn = (qemu_void_fn)dlsym(sQemuHandle, "qemu_ios_ui_pause");
    sResumeFn = (qemu_void_fn)dlsym(sQemuHandle, "qemu_ios_ui_resume");
    sQuitFn = (qemu_void_fn)dlsym(sQemuHandle, "qemu_ios_ui_quit");
    sResetFn = (qemu_void_fn)dlsym(sQemuHandle, "qemu_ios_ui_reset");
    sBuildIDFn = (qemu_get_string_fn)dlsym(sQemuHandle, "qemu_ios_build_id");

    if (!sMainFn || !sAttachFn || !sFrameFn || !sTouchFn || !sButtonFn) {
        NSString *msg = @"Loaded qemu-ios dylib is missing required entry points.";
        if (error) {
            *error = [NSError errorWithDomain:@"com.lighttouch.ios"
                                         code:501
                                     userInfo:@{NSLocalizedDescriptionKey: msg}];
        }
        dlclose(sQemuHandle);
        sQemuHandle = NULL;
        return NO;
    }

    const char *build = sBuildIDFn ? sBuildIDFn() : NULL;
    [self emitLog:[NSString stringWithFormat:@"[engine] Loaded %@ (%@), build %@",
                   [loadedPath lastPathComponent], loadedJIT ? @"JIT" : @"TCI interpreter",
                   build ? [NSString stringWithUTF8String:build] : @"?"]];
    return YES;
}

#pragma mark - start / stop

- (BOOL)startVMWithArguments:(NSArray<NSString *> *)arguments
                 environment:(NSDictionary<NSString *, NSString *> *)environment
                       error:(NSError * _Nullable * _Nullable)error {
    if (arguments.count == 0) {
        if (error) {
            *error = [NSError errorWithDomain:@"com.lighttouch.ios"
                                         code:400
                                     userInfo:@{NSLocalizedDescriptionKey: @"Missing QEMU arguments"}];
        }
        return NO;
    }

    @synchronized(self) {
        if (sQemuMainStarted) {
            if (error) {
                *error = [NSError errorWithDomain:@"com.lighttouch.ios"
                                             code:409
                                         userInfo:@{NSLocalizedDescriptionKey:
                    @"qemu-ios can only start once per app launch. Relaunch LightTouch to boot another device."}];
            }
            return NO;
        }
    }

    if (![self loadEngineWithError:error]) return NO;

    __block BOOL alreadyActive = NO;
    dispatch_sync(self.stateQueue, ^{
        if (self.vmState != QemuVMStateStopped) {
            alreadyActive = YES;
            return;
        }
        self.vmState = QemuVMStateRunning;
        self.isRunning = YES;
        self.lastFramebufferData = nil;
        self.lastSerial = UINT64_MAX;
        self.touchDown = NO;
        self.backgroundPaused = NO;
        self.loggedReady = NO;
        self.loggedStorageFailure = NO;
        self.loggedGuestShutdown = NO;
    });
    if (alreadyActive) return YES;

    @synchronized(self) {
        sQemuMainStarted = YES;
    }
    self.qemuArguments = arguments;
    self.qemuEnvironment = environment;
    self.framePending = YES;

    if (sForegroundFn) sForegroundFn(true);
    if (sAttachFn) sAttachFn(ltQemuFrameNotify, (__bridge void *)self);

    [self installLifecycleObservers];
    [self startFrameTimer];

    [self emitLog:[NSString stringWithFormat:@"[engine] Starting qemu-ios (%@): %@",
                   [self engineBackendDescription],
                   [arguments componentsJoinedByString:@" "]]];

    NSThread *thread = [[NSThread alloc] initWithTarget:self
                                               selector:@selector(runQemuThread:)
                                                 object:nil];
    thread.name = @"qemu";
    thread.stackSize = 8 << 20;
    thread.qualityOfService = NSQualityOfServiceUserInteractive;
    self.qemuThread = thread;
    [thread start];

    [self emitStateChange:YES message:@"Starting qemu-ios (engine linked)"];
    return YES;
}

- (void)runQemuThread:(id)unused {
    @autoreleasepool {
        NSDictionary<NSString *, NSString *> *env = self.qemuEnvironment;
        for (NSString *key in env) {
            setenv(key.UTF8String, env[key].UTF8String, 1);
        }
        NSArray<NSString *> *arguments = self.qemuArguments;
        int argc = (int)arguments.count;
        char **argv = (char **)calloc((size_t)argc + 1, sizeof(char *));
        if (argv) {
            for (int i = 0; i < argc; i++) {
                argv[i] = strdup(arguments[i].UTF8String ?: "");
            }
            sMainFn(argc, argv);
            for (int i = 0; i < argc; i++) free(argv[i]);
            free(argv);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [self handleQemuExit];
        });
    }
}

- (void)handleQemuExit {
    [self stopFrameTimer];
    dispatch_sync(self.stateQueue, ^{
        self.vmState = QemuVMStateStopped;
        self.isRunning = NO;
    });
    [self emitLog:@"[engine] qemu_ios_main returned; VM exited"];
    [self emitStateChange:NO message:@"VM exited"];
}

- (void)startFrameTimer {
    [self stopFrameTimer];
    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, self.frameQueue);
    dispatch_source_set_timer(timer, DISPATCH_TIME_NOW, NSEC_PER_SEC / 60, NSEC_PER_MSEC * 4);
    __weak typeof(self) weakSelf = self;
    dispatch_source_set_event_handler(timer, ^{
        [weakSelf pumpFrame];
    });
    dispatch_sync(self.stateQueue, ^{
        self.frameTimer = timer;
    });
    dispatch_resume(timer);
}

- (void)stopFrameTimer {
    __block dispatch_source_t timer = nil;
    dispatch_sync(self.stateQueue, ^{
        timer = self.frameTimer;
        self.frameTimer = nil;
    });
    if (timer) dispatch_source_cancel(timer);
}

- (void)pumpFrame {
    if (!sFrameFn || !sReadyFn) return;
    if (!sReadyFn()) return;

    if (self.pendingQuit) {
        self.pendingQuit = NO;
        [self emitLog:@"[engine] VM became ready; honoring pending quit request"];
        if (sQuitFn) sQuitFn();
        return;
    }

    if (!self.loggedReady) {
        self.loggedReady = YES;
        [self emitLog:@"[engine] VM is running (qemu_ios_ui_ready)"];
    }
    if (sStorageFailedFn && sStorageFailedFn() && !self.loggedStorageFailure) {
        self.loggedStorageFailure = YES;
        [self emitLog:@"[error] Host NAND storage failure reported by qemu-ios"];
        [self setStatusMessage:@"Storage failure — relaunch after freeing space"];
    }
    if (sShutdownConfirmedFn && sShutdownConfirmedFn() && !self.loggedGuestShutdown) {
        self.loggedGuestShutdown = YES;
        [self emitLog:@"[engine] Guest confirmed power-off"];
    }

    const void *pixels = NULL;
    int w = 0, h = 0;
    uint64_t serial = self.lastSerial;
    if (!sFrameFn(&pixels, &w, &h, &serial)) return;
    if (!pixels || w <= 0 || h <= 0 || serial == self.lastSerial) return;
    self.lastSerial = serial;
    self.framePending = NO;

    NSUInteger byteCount = (NSUInteger)w * (NSUInteger)h * 4;
    NSData *data = [NSData dataWithBytes:pixels length:byteCount];
    dispatch_sync(self.stateQueue, ^{
        self.lastFramebufferData = data;
        self.framebufferWidth = w;
        self.framebufferHeight = h;
    });
    QemuFramebufferCallback cb = self.onFramebufferUpdate;
    if (cb) {
        dispatch_async(dispatch_get_main_queue(), ^{
            cb(data, w, h);
        });
    }
}

#pragma mark - lifecycle

- (void)installLifecycleObservers {
    if (self.observersInstalled) return;
    self.observersInstalled = YES;
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(appWillResignActive:)
                                                 name:UIApplicationWillResignActiveNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(appDidBecomeActive:)
                                                 name:UIApplicationDidBecomeActiveNotification
                                               object:nil];
}

- (void)appWillResignActive:(NSNotification *)note {
    __block BOOL running = NO;
    dispatch_sync(self.stateQueue, ^{
        running = (self.vmState == QemuVMStateRunning);
        if (running) {
            self.vmState = QemuVMStatePaused;
            self.backgroundPaused = YES;
        }
    });
    if (!running) return;
    [self emitLog:@"[engine] App resigned active; pausing VM and disabling GL"];
    if (sForegroundFn) sForegroundFn(false);
    if (sPauseFn && sReadyFn && sReadyFn()) sPauseFn();
    [self emitStateChange:YES message:@"Paused (background)"];
}

- (void)appDidBecomeActive:(NSNotification *)note {
    __block BOOL shouldResume = NO;
    dispatch_sync(self.stateQueue, ^{
        shouldResume = self.backgroundPaused && self.vmState == QemuVMStatePaused;
        if (shouldResume) {
            self.backgroundPaused = NO;
            self.vmState = QemuVMStateRunning;
        }
    });
    if (!shouldResume) return;
    [self emitLog:@"[engine] App became active; resuming VM"];
    if (sForegroundFn) sForegroundFn(true);
    if (sResumeFn && sReadyFn && sReadyFn()) sResumeFn();
    [self emitStateChange:YES message:@"Resumed"];
}

- (void)pauseVM {
    __block BOOL didPause = NO;
    dispatch_sync(self.stateQueue, ^{
        if (self.vmState != QemuVMStateRunning) return;
        self.vmState = QemuVMStatePaused;
        self.backgroundPaused = NO;
        didPause = YES;
    });
    if (!didPause) return;
    if (sPauseFn && sReadyFn && sReadyFn()) sPauseFn();
    [self emitLog:@"[engine] VM paused"];
    [self emitStateChange:YES message:@"Paused"];
}

- (void)resumeVM {
    __block BOOL didResume = NO;
    dispatch_sync(self.stateQueue, ^{
        if (self.vmState != QemuVMStatePaused) return;
        self.vmState = QemuVMStateRunning;
        self.backgroundPaused = NO;
        didResume = YES;
    });
    if (!didResume) return;
    if (sForegroundFn) sForegroundFn(true);
    if (sResumeFn && sReadyFn && sReadyFn()) sResumeFn();
    [self emitLog:@"[engine] VM resumed"];
    [self emitStateChange:YES message:@"Resumed"];
}

- (void)stopVM {
    __block BOOL didStop = NO;
    dispatch_sync(self.stateQueue, ^{
        if (self.vmState == QemuVMStateStopped) return;
        self.vmState = QemuVMStateStopped;
        self.isRunning = NO;
        self.backgroundPaused = NO;
        didStop = YES;
    });
    if (!didStop) return;
    if (sQuitFn && sReadyFn && sReadyFn()) {
        sQuitFn();
        [self emitLog:@"[engine] VM stop requested"];
    } else {
        // QEMU has not finished initializing yet; ask the frame pump to quit as soon as it is ready.
        self.pendingQuit = YES;
        [self startFrameTimer];
        [self emitLog:@"[engine] VM stop queued until qemu-ios finishes starting"];
    }
    [self emitStateChange:NO message:@"Stopped"];
}

- (void)resetVM {
    __block BOOL canReset = NO;
    dispatch_sync(self.stateQueue, ^{
        canReset = (self.vmState != QemuVMStateStopped);
    });
    if (!canReset) return;
    [self emitLog:@"[engine] VM reset requested"];
    if (sResetFn && sReadyFn && sReadyFn()) sResetFn();
}

#pragma mark - input

- (void)sendTouchAtX:(CGFloat)x y:(CGFloat)y isDown:(BOOL)isDown {
    __block BOOL active = NO;
    dispatch_sync(self.stateQueue, ^{
        active = (self.vmState == QemuVMStateRunning || self.vmState == QemuVMStatePaused);
    });
    if (!active || !sTouchFn) return;
    double nx = fmin(fmax((double)x, 0.0), 1.0);
    double ny = fmin(fmax((double)y, 0.0), 1.0);
    if (isDown) {
        int phase = self.touchDown ? 1 : 0; // update : begin
        self.touchDown = YES;
        sTouchFn(0, phase, nx, ny);
    } else {
        if (!self.touchDown) return;
        self.touchDown = NO;
        sTouchFn(0, 2, nx, ny); // end
    }
}

- (void)pressHomeButton:(BOOL)isDown {
    if (!sButtonFn || !sQemuMainStarted) return;
    sButtonFn(0, isDown ? true : false);
}

- (void)pressPowerButton:(BOOL)isDown {
    if (!sButtonFn || !sQemuMainStarted) return;
    sButtonFn(1, isDown ? true : false);
}

- (void)pressVolumeUp:(BOOL)isUp isDown:(BOOL)isDown {
    if (!sButtonFn || !sQemuMainStarted) return;
    sButtonFn(isUp ? 2 : 3, isDown ? true : false);
}

#pragma mark - utilities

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
        // qemu-ios publishes tightly packed BGRA bytes.
        CGImageRef cgImage = CGImageCreate((size_t)w,
                                           (size_t)h,
                                           8,
                                           32,
                                           (size_t)(w * 4),
                                           colorSpace,
                                           kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst,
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

- (void)dealloc {
    if (_observersInstalled) {
        [[NSNotificationCenter defaultCenter] removeObserver:self];
    }
    [self stopFrameTimer];
}

@end
