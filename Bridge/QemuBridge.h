#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^QemuFramebufferCallback)(NSData *rgbaData, NSInteger width, NSInteger height);
typedef void (^QemuStateCallback)(BOOL isRunning, NSString * _Nullable statusMessage);
typedef void (^QemuConsoleLogCallback)(NSString *line);

typedef NS_ENUM(NSInteger, QemuVMState) {
    QemuVMStateStopped = 0,
    QemuVMStateBooting,
    QemuVMStateRunning,
    QemuVMStatePaused
};

@interface QemuBridge : NSObject

@property (class, readonly, strong) QemuBridge *shared;

@property (nonatomic, readonly) QemuVMState state;
@property (nonatomic, readonly) BOOL isRunning;
@property (nonatomic, readonly) BOOL isQemuLinked;
@property (nonatomic, readonly) BOOL networkEnabled;
@property (nonatomic, readonly) NSInteger framebufferWidth;
@property (nonatomic, readonly) NSInteger framebufferHeight;

@property (nonatomic, copy, nullable) QemuFramebufferCallback onFramebufferUpdate;
@property (nonatomic, copy, nullable) QemuStateCallback onStateChange;
@property (nonatomic, copy, nullable) QemuConsoleLogCallback onConsoleLog;

/// Checks whether JIT (CS_DEBUGGED) is currently active on this iOS process.
- (BOOL)isJITEnabled;

/// Starts the QEMU-iOS VM with default networking (enabled) and no extra boot args.
- (BOOL)startVMWithIPSWPath:(NSString *)ipswPath
                deviceModel:(NSString *)deviceModel
                      width:(NSInteger)width
                     height:(NSInteger)height
                      error:(NSError * _Nullable * _Nullable)error;

/// Starts the QEMU-iOS VM with SLiRP networking and custom kernel boot arguments.
- (BOOL)startVMWithIPSWPath:(NSString *)ipswPath
                deviceModel:(NSString *)deviceModel
                      width:(NSInteger)width
                     height:(NSInteger)height
             networkEnabled:(BOOL)networkEnabled
                   bootArgs:(nullable NSString *)bootArgs
                      error:(NSError * _Nullable * _Nullable)error;

/// Stages/installs a compatible .ipa into the VM's app directory.
- (BOOL)installIPA:(NSString *)ipaPath
              toVM:(NSString *)vmID
             error:(NSError * _Nullable * _Nullable)error;

/// Captures the current framebuffer as a UIImage.
- (nullable UIImage *)captureScreenshot;

/// Stops the running VM.
- (void)stopVM;

/// Resets/reboots the running VM.
- (void)resetVM;

/// Sends a touch event in normalized [0.0, 1.0] or pixel coordinates.
- (void)sendTouchAtX:(CGFloat)x y:(CGFloat)y isDown:(BOOL)isDown;

/// Hardware button events.
- (void)pressHomeButton:(BOOL)isDown;
- (void)pressPowerButton:(BOOL)isDown;
- (void)pressVolumeUp:(BOOL)isUp isDown:(BOOL)isDown;

@end

NS_ASSUME_NONNULL_END
