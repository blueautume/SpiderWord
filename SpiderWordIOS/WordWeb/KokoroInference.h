#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// A request can be cancelled from another thread while ONNX is executing.
@interface KokoroSynthesisRequest : NSObject
@property(nonatomic, readonly, getter=isCancelled) BOOL cancelled;
- (void)cancel;
@end

@interface KokoroInference : NSObject
- (nullable instancetype)initWithModelURL:(NSURL *)modelURL
                                    error:(NSError **)error NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
- (nullable NSData *)inferTokens:(NSData *)tokens
                           style:(NSData *)style
                         request:(KokoroSynthesisRequest *)request
                           error:(NSError **)error
    NS_SWIFT_NAME(infer(tokens:style:request:));
@end

NS_ASSUME_NONNULL_END
