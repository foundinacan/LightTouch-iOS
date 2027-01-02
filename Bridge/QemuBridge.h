#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^QemuFramebufferCallback)(NSData *pixelData, NSInteger width, NSInteger height);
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
/// YES when the embedded libqemu-arm-jit.dylib will be loaded instead of the interpreter.
@property (nonatomic, readonly) BOOL willUseJIT;
/// YES once qemu_ios_main has been started in this process (it can only start once per launch).
@property (nonatomic, readonly) BOOL hasStartedEngine;
@property (nonatomic, readonly, copy) NSString *engineBackendDescription;

@property (nonatomic, copy, nullable) QemuFramebufferCallback onFramebufferUpdate;
@property (nonatomic, copy, nullable) QemuStateCallback onStateChange;
@property (nonatomic, copy, nullable) QemuConsoleLogCallback onConsoleLog;

/// Checks whether JIT (CS_DEBUGGED) is currently active on this iOS process.
- (BOOL)isJITEnabled;

/// Starts the embedded qemu-ios engine with an already-built argv (see PreparedDevice.swift).
/// QEMU can only be initialized once per process; a second call fails with an explanatory error.
- (BOOL)startVMWithArguments:(NSArray<NSString *> *)arguments
                 environment:(NSDictionary<NSString *, NSString *> *)environment
                       error:(NSError * _Nullable * _Nullable)error;

/// Stages/installs a compatible .ipa into the VM's app directory.
- (BOOL)installIPA:(NSString *)ipaPath
              toVM:(NSString *)vmID
             error:(NSError * _Nullable * _Nullable)error;

/// Captures the current framebuffer as a UIImage.
- (nullable UIImage *)captureScreenshot;

/// Pauses/resumes the running VM.
- (void)pauseVM;
- (void)resumeVM;

/// Stops the running VM (requests QEMU to quit; it cannot be restarted in the same process).
- (void)stopVM;

/// Resets/reboots the running VM.
- (void)resetVM;

/// Sends a touch event in normalized [0.0, 1.0] coordinates.
- (void)sendTouchAtX:(CGFloat)x y:(CGFloat)y isDown:(BOOL)isDown
    NS_SWIFT_NAME(sendTouch(atX:y:isDown:));

/// Hardware button events.
- (void)pressHomeButton:(BOOL)isDown;
- (void)pressPowerButton:(BOOL)isDown;
- (void)pressVolumeUp:(BOOL)isUp isDown:(BOOL)isDown;

@end

NS_ASSUME_NONNULL_END
