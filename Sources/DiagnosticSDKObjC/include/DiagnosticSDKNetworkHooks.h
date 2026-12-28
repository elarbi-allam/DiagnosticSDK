#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, DiagnosticSDKTaskCaptureChannel) {
    DiagnosticSDKTaskCaptureChannelStateObservation = 0,
    DiagnosticSDKTaskCaptureChannelCompletionHandler,
    DiagnosticSDKTaskCaptureChannelSessionDelegate,
};

@protocol DiagnosticSDKNetworkEventObserving <NSObject>

- (void)networkTaskWillResume:(NSURLSessionTask *)task
    NS_SWIFT_NAME(networkTaskWillResume(_:));

- (void)networkTask:(NSURLSessionTask *)task didReceiveResponseData:(NSData *)data
    NS_SWIFT_NAME(networkTask(_:didReceiveResponseData:));

- (void)networkTask:(NSURLSessionTask *)task
    didCompleteWithResponseBody:(nullable NSData *)responseBody
                          error:(nullable NSError *)error
    NS_SWIFT_NAME(networkTask(_:didCompleteWithResponseBody:error:));

- (void)networkTask:(NSURLSessionTask *)task didCompleteInSessionDelegateWithError:(nullable NSError *)error
    NS_SWIFT_NAME(networkTask(_:didCompleteInSessionDelegateWithError:));

- (void)networkTaskDidFinishTransfer:(NSURLSessionTask *)task
    NS_SWIFT_NAME(networkTaskDidFinishTransfer(_:));

- (void)networkTask:(NSURLSessionTask *)task didFinishCollectingMetrics:(NSURLSessionTaskMetrics *)metrics
    NS_SWIFT_NAME(networkTask(_:didFinishCollectingMetrics:));

@end

@protocol DiagnosticSDKTaskResumeGating <NSObject>

- (BOOL)holdResumeOfTask:(NSURLSessionTask *)task performingResumeWhenReleased:(void (^)(void))performResume
    NS_SWIFT_NAME(holdResume(of:performingResumeWhenReleased:));

@end

@interface DiagnosticSDKNetworkHooks : NSObject

@property (class, nullable, strong) id<DiagnosticSDKNetworkEventObserving> eventObserver;
@property (class, nullable, strong) id<DiagnosticSDKTaskResumeGating> taskResumeGate;

+ (void)installHooks;

+ (DiagnosticSDKTaskCaptureChannel)captureChannelForTask:(NSURLSessionTask *)task
    NS_SWIFT_NAME(captureChannel(for:));

+ (nullable NSData *)uploadBodyForTask:(NSURLSessionTask *)task
    NS_SWIFT_NAME(uploadBody(for:));

+ (BOOL)isTaskExcludedFromCapture:(NSURLSessionTask *)task
    NS_SWIFT_NAME(isTaskExcludedFromCapture(_:));

+ (void)excludeSessionFromCapture:(NSURLSession *)session
    NS_SWIFT_NAME(excludeSessionFromCapture(_:));

+ (void)markTask:(NSURLSessionTask *)task asReplayedFromRecordingWithID:(NSString *)recordingID
    NS_SWIFT_NAME(markTask(_:asReplayedFromRecordingWithID:));

+ (nullable NSString *)replayedRecordingIDForTask:(NSURLSessionTask *)task
    NS_SWIFT_NAME(replayedRecordingID(for:));

+ (nullable NSURLSessionTask *)relayOriginTaskForTask:(NSURLSessionTask *)task
    NS_SWIFT_NAME(relayOriginTask(for:));

+ (nullable NSString *)deliveringURLProtocolNameForTask:(NSURLSessionTask *)task
    NS_SWIFT_NAME(deliveringURLProtocolName(for:));

+ (nullable NSURLSessionTask *)taskOfURLProtocol:(NSURLProtocol *)protocol
    NS_SWIFT_NAME(task(of:));

- (instancetype)init NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
