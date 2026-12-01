#import "SVMedia.h"
#import "SVLanguage.h"
#import <AudioToolbox/AudioToolbox.h>
#import <errno.h>
#import <stdio.h>
#import <unistd.h>

static NSError *SVError(NSString *key) {
    return [NSError errorWithDomain:@"io.github.rromuss.svam" code:1
                           userInfo:@{NSLocalizedDescriptionKey: SVText(key), @"SVMessageKey":key}];
}

static AVURLAsset *Asset(NSURL *url) {
    return [AVURLAsset URLAssetWithURL:url options:@{AVURLAssetPreferPreciseDurationAndTimingKey:@YES}];
}

static FourCharCode Codec(AVAssetTrack *track) {
    CMFormatDescriptionRef format = (__bridge CMFormatDescriptionRef)track.formatDescriptions.firstObject;
    return format ? CMFormatDescriptionGetMediaSubType(format) : 0;
}

static BOOL LegacyQuickTimeAudio(FourCharCode codec) {
    // Some AVFoundation versions pass these QuickTime-only sample entries into an mp42 file.
    // Encode a standard MP4 audio track instead (MP4RA, QuickTime audio sample entries).
    return codec == kAudioFormatULaw || codec == kAudioFormatALaw || codec == kAudioFormatAppleIMA4 ||
           codec == kAudioFormatQDesign || codec == kAudioFormatQDesign2;
}

static CMTimeRange MediaRange(AVAssetTrack *track) {
    // The track timeRange includes empty leading edits when the first packet starts late.
    CMTimeRange range = kCMTimeRangeInvalid;
    for (AVAssetTrackSegment *segment in track.segments) {
        if (segment.empty) continue;
        CMTimeRange target = segment.timeMapping.target;
        range = CMTIMERANGE_IS_VALID(range) ? CMTimeRangeGetUnion(range, target) : target;
    }
    return CMTIMERANGE_IS_VALID(range) ? range : track.timeRange;
}

static BOOL InsertTrack(AVMutableComposition *composition, AVAssetTrack *source, NSError **error) {
    AVMutableCompositionTrack *track = [composition addMutableTrackWithMediaType:source.mediaType
                                                              preferredTrackID:kCMPersistentTrackID_Invalid];
    track.preferredTransform = source.preferredTransform;
    return [track insertTimeRange:MediaRange(source) ofTrack:source atTime:kCMTimeZero error:error];
}

static BOOL Export(AVAsset *asset, NSString *preset, NSString *fileType, NSURL *url, NSError **error) {
    AVAssetExportSession *session = [[AVAssetExportSession alloc] initWithAsset:asset presetName:preset];
    if (![session.supportedFileTypes containsObject:fileType]) {
        *error = SVError(@"error.container"); return NO;
    }
    session.outputURL = url;
    session.outputFileType = fileType;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [session exportAsynchronouslyWithCompletionHandler:^{ dispatch_semaphore_signal(done); }];
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    if (session.status == AVAssetExportSessionStatusCompleted) return YES;
    *error = session.error ?: SVError(@"error.export");
    return NO;
}

static BOOL MatchesTiming(AVAssetTrack *track, CMTime duration) {
    if (!track) return NO;
    CMTimeRange range = MediaRange(track);
    if (!CMTIMERANGE_IS_VALID(range)) return NO;
    // MP4 movie edit lists can round presentation times to the movie clock.
    const double tolerance = 0.002;
    return fabs(CMTimeGetSeconds(range.start)) <= tolerance &&
           fabs(CMTimeGetSeconds(CMTimeSubtract(range.duration, duration))) <= tolerance;
}

static BOOL Verify(NSURL *url, AVAssetTrack *video, FourCharCode soundFormat, CMTime audioDuration, NSError **error) {
    AVURLAsset *out = Asset(url);
    AVAssetTrack *v = [out tracksWithMediaType:AVMediaTypeVideo].firstObject;
    AVAssetTrack *a = [out tracksWithMediaType:AVMediaTypeAudio].firstObject;
    if (Codec(v) != Codec(video) || !MatchesTiming(v, MediaRange(video).duration) ||
        Codec(a) != soundFormat || !MatchesTiming(a, audioDuration)) {
        *error = SVError(@"error.tracks"); return NO;
    }
    return YES;
}

// Use separate writer settings per track. Encoding AAC in the final container lets
// the writer set its priming and remainder edits exactly once.
static BOOL WriteSamples(AVMutableComposition *mix, AVAssetTrack *video, AVAssetTrack *audio,
                         BOOL encodeAudio, NSURL *url, NSError **error) {
    AVAssetReader *reader = [[AVAssetReader alloc] initWithAsset:mix error:error];
    AVAssetWriter *writer = [[AVAssetWriter alloc] initWithURL:url fileType:AVFileTypeMPEG4 error:error];
    if (!reader || !writer) return NO;
    writer.movieTimeScale = 60000;
    NSArray<NSString *> *types = @[AVMediaTypeVideo, AVMediaTypeAudio];
    NSMutableArray<AVAssetReaderTrackOutput *> *outputs = [NSMutableArray array];
    NSMutableArray<AVAssetWriterInput *> *inputs = [NSMutableArray array];
    for (NSString *type in types) {
        AVAssetTrack *track = [mix tracksWithMediaType:type].firstObject;
        BOOL decode = encodeAudio && [type isEqual:AVMediaTypeAudio];
        NSDictionary *settings = decode ? @{AVFormatIDKey:@(kAudioFormatLinearPCM)} : nil;
        AVAssetReaderTrackOutput *output = [[AVAssetReaderTrackOutput alloc] initWithTrack:track outputSettings:settings];
        output.alwaysCopiesSampleData = NO;
        if (![reader canAddOutput:output]) { *error = SVError(@"error.inputs"); return NO; }
        [reader addOutput:output];
        [outputs addObject:output];
    }
    if (![reader startReading]) { *error = reader.error ?: SVError(@"error.inputs"); return NO; }
    CMSampleBufferRef pending[2] = {NULL, NULL};
    BOOL complete = NO;
    @try {
        for (NSUInteger i=0; i<2; i++) {
            // A composition can begin with a timing marker without a media format.
            while ((pending[i] = [outputs[i] copyNextSampleBuffer])) {
                if (CMSampleBufferGetFormatDescription(pending[i]) && CMSampleBufferGetNumSamples(pending[i])) break;
                CFRelease(pending[i]);
                pending[i] = NULL;
            }
            if (!pending[i]) { *error = reader.error ?: SVError(@"error.inputs"); return NO; }
            CMFormatDescriptionRef format = CMSampleBufferGetFormatDescription(pending[i]);
            NSMutableDictionary *settings = nil;
            if (encodeAudio && i == 1) {
                const AudioStreamBasicDescription *pcm = CMAudioFormatDescriptionGetStreamBasicDescription(format);
                if (!pcm) { *error = SVError(@"error.inputs"); return NO; }
                settings = [@{AVFormatIDKey:@(kAudioFormatMPEG4AAC), AVSampleRateKey:@(pcm->mSampleRate),
                              AVNumberOfChannelsKey:@(pcm->mChannelsPerFrame)} mutableCopy];
                size_t size = 0;
                const AudioChannelLayout *layout = CMAudioFormatDescriptionGetChannelLayout(format, &size);
                if (layout && size) settings[AVChannelLayoutKey] = [NSData dataWithBytes:layout length:size];
            }
            AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:types[i]
                            outputSettings:settings sourceFormatHint:format];
            if (i == 0) {
                input.transform = video.preferredTransform;
                input.mediaTimeScale = video.naturalTimeScale;
            }
            if (![writer canAddInput:input]) { *error = SVError(@"error.container"); return NO; }
            [writer addInput:input];
            [inputs addObject:input];
        }
        if (![writer startWriting]) { *error = writer.error ?: SVError(@"error.export"); return NO; }
        [writer startSessionAtSourceTime:kCMTimeZero];
        BOOL finished[2] = {NO, NO};
        while (!finished[0] || !finished[1]) @autoreleasepool {
            if (writer.status != AVAssetWriterStatusWriting || reader.status == AVAssetReaderStatusFailed) {
                *error = writer.error ?: reader.error ?: SVError(@"error.export"); return NO;
            }
            BOOL moved = NO;
            for (NSUInteger i=0; i<2; i++) {
                if (finished[i] || !inputs[i].readyForMoreMediaData) continue;
                moved = YES;
                CMSampleBufferRef sample = pending[i] ?: [outputs[i] copyNextSampleBuffer];
                pending[i] = NULL;
                if (!sample) {
                    if (reader.status == AVAssetReaderStatusFailed) { *error = reader.error; return NO; }
                    [inputs[i] markAsFinished];
                    finished[i] = YES;
                } else {
                    BOOL ok = [inputs[i] appendSampleBuffer:sample];
                    CFRelease(sample);
                    if (!ok) { *error = writer.error ?: SVError(@"error.export"); return NO; }
                }
            }
            if (!moved) [NSThread sleepForTimeInterval:0.002];
        }
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        [writer finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(done); }];
        dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
        complete = writer.status == AVAssetWriterStatusCompleted;
        if (!complete) { *error = writer.error ?: SVError(@"error.export"); return NO; }
    } @finally {
        for (NSUInteger i=0; i<2; i++) if (pending[i]) CFRelease(pending[i]);
        if (!complete) {
            [reader cancelReading];
            if (writer.status == AVAssetWriterStatusWriting) [writer cancelWriting];
        }
    }
    return Verify(url, video, encodeAudio ? kAudioFormatMPEG4AAC : Codec(audio), MediaRange(audio).duration, error);
}

static NSURL *Publish(NSURL *temporary, SVPair *pair, NSError **error) {
    for (NSUInteger version = 1; ; version++) {
        NSString *name = version == 1 ? pair.baseName :
            [NSString stringWithFormat:@"%@_v%lu", pair.baseName, (unsigned long)version];
        NSURL *url = [pair.folder URLByAppendingPathComponent:[name stringByAppendingPathExtension:@"mp4"]];
        // The exclusive rename also protects against another copy of SVAM finishing at the same time.
        if (renamex_np(temporary.fileSystemRepresentation, url.fileSystemRepresentation, RENAME_EXCL) == 0) return url;
        int failure = errno;
        if (failure == ENOTSUP || failure == EINVAL) {
            if (link(temporary.fileSystemRepresentation, url.fileSystemRepresentation) == 0) return url;
            failure = errno;
        }
        if (failure == EEXIST) continue;
        *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:failure userInfo:@{NSFilePathErrorKey:url.path}];
        return nil;
    }
}

NSURL *SVMerge(SVPair *pair, NSError **error) {
    NSError *failure = nil;
    // Tracks have a weak reference to their asset. Keep both owners alive for the entire export.
    __attribute__((objc_precise_lifetime)) AVURLAsset *videoAsset = Asset(pair.video);
    __attribute__((objc_precise_lifetime)) AVURLAsset *audioAsset = Asset(pair.audio);
    AVAssetTrack *video = [videoAsset tracksWithMediaType:AVMediaTypeVideo].firstObject;
    AVAssetTrack *audio = [audioAsset tracksWithMediaType:AVMediaTypeAudio].firstObject;
    if (![pair.video.pathExtension.lowercaseString isEqual:@"mp4"] ||
        ![pair.audio.pathExtension.lowercaseString isEqual:@"mp4"] || !Codec(video) || !Codec(audio)) {
        if (error) *error = SVError(@"error.inputs"); return nil;
    }
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *work = [pair.folder URLByAppendingPathComponent:
                   [@".svam-work-" stringByAppendingString:NSUUID.UUID.UUIDString] isDirectory:YES];
    if (![fm createDirectoryAtURL:work withIntermediateDirectories:NO attributes:nil error:&failure]) {
        if (error) *error = failure; return nil;
    }
    NSURL *result = nil;
    @try {
        AVMutableComposition *mix = [AVMutableComposition composition];
        NSURL *copy = [work URLByAppendingPathComponent:@"copy.mp4"];
        NSURL *samples = [work URLByAppendingPathComponent:@"samples.mp4"];
        NSURL *aac = [work URLByAppendingPathComponent:@"aac.mp4"];
        BOOL legacy = LegacyQuickTimeAudio(Codec(audio));
        if (!InsertTrack(mix, video, &failure) || !InsertTrack(mix, audio, &failure)) {
            result = nil;
        } else if (!legacy && Export(mix, AVAssetExportPresetPassthrough, AVFileTypeMPEG4, copy, &failure) &&
                   Verify(copy, video, Codec(audio), MediaRange(audio).duration, &failure)) {
            result = Publish(copy, pair, &failure);
        } else if (!legacy && WriteSamples(mix, video, audio, NO, samples, &failure)) {
            result = Publish(samples, pair, &failure);
        } else if (WriteSamples(mix, video, audio, YES, aac, &failure)) {
            result = Publish(aac, pair, &failure);
        }
    } @finally {
        [fm removeItemAtURL:work error:nil];
    }
    if (!result && error) *error = failure ?: SVError(@"error.export");
    return result;
}
