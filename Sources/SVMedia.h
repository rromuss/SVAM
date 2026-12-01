#import <AVFoundation/AVFoundation.h>

@interface SVPair : NSObject
@property (nonatomic, readonly) NSURL *video;
@property (nonatomic, readonly) NSURL *audio;
@property (nonatomic, readonly) NSURL *folder;
@property (nonatomic, readonly) NSString *baseName;
@property (nonatomic, readonly) NSString *label;
+ (instancetype)simpleVideo:(NSURL *)video audio:(NSURL *)audio;
@end

@interface SVNotice : NSObject
@property (nonatomic, readonly) NSString *label;
@property (nonatomic, readonly) NSString *messageKey;
@end

@interface SVScan : NSObject
@property (nonatomic, readonly) NSArray<SVPair *> *pairs;
@property (nonatomic, readonly) NSArray<SVNotice *> *notices;
+ (instancetype)scanFolder:(NSURL *)root;
@end

// Call from a worker queue. The result appears atomically when both tracks are complete.
NSURL *SVMerge(SVPair *pair, NSError **error);
