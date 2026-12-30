#import <XCTest/XCTest.h>
#import <AliyunOSSKit/AliyunOSSConfiguration.h>
#import <AliyunOSSKit/AliyunOSSFileRequest.h>

@interface AliyunOSSKitDemoTests : XCTestCase
@end

@implementation AliyunOSSKitDemoTests

#pragma mark - OSS 水印文件名标记

- (void)testWatermarkNameFlagHelpers {
    XCTAssertEqualObjects(AliyunOSSNameFlagWatermark, @"-WM");
    XCTAssertEqualObjects(AliyunOSSNameFlagByAppendingWatermark(nil), @"-WM");
    XCTAssertEqualObjects(AliyunOSSNameFlagByAppendingWatermark(@""), @"-WM");
    XCTAssertEqualObjects(AliyunOSSNameFlagByAppendingWatermark(@"-ANN"), @"-ANN-WM");
    XCTAssertEqualObjects(AliyunOSSNameFlagByAppendingWatermark(@"-ANN-WM"), @"-ANN-WM");

    XCTAssertEqualObjects(AliyunOSSObjectKeyByAppendingWatermarkNameFlag(@"dir/a.jpg"), @"dir/a-WM.jpg");
    XCTAssertEqualObjects(AliyunOSSObjectKeyByAppendingWatermarkNameFlag(@"dir/a-ANN.jpg"), @"dir/a-ANN-WM.jpg");
    XCTAssertEqualObjects(AliyunOSSObjectKeyByAppendingWatermarkNameFlag(@"dir/a-ANN-WM.jpg"), @"dir/a-ANN-WM.jpg");
    XCTAssertEqualObjects(AliyunOSSObjectKeyByAppendingWatermarkNameFlag(@"dir/noext"), @"dir/noext-WM");
    XCTAssertEqualObjects(AliyunOSSObjectKeyByAppendingWatermarkNameFlag(nil), @"");
}

- (void)testWatermarkAppliedStatusAndMetadataKey {
    AliyunOSSConfiguration *config = [AliyunOSSConfiguration sharedConfiguration];
    AliyunOSSImageWatermarkHandler oldHandler = config.imageWatermarkHandler;

    UIImage *sourceImage = [self _testSolidImageWithSize:CGSizeMake(8, 8) color:[UIColor grayColor]];
    XCTAssertNotNil(sourceImage);

    @try {
        // 未注册处理器：不改图，也不标记成功
        config.imageWatermarkHandler = nil;
        BOOL applied = YES;
        UIImage *output = AliyunOSSApplyImageWatermarkWithResult(sourceImage, @"dir/a.jpg", nil, &applied);
        XCTAssertFalse(applied);
        XCTAssertEqual(output, sourceImage);

        // 处理器返回 nil（嵌入失败）：回退原图，标记失败
        config.imageWatermarkHandler = ^UIImage * _Nullable(UIImage *image, NSDictionary<NSString *, id> *metadata) {
            return nil;
        };
        applied = YES;
        output = AliyunOSSApplyImageWatermarkWithResult(sourceImage, @"dir/a.jpg", nil, &applied);
        XCTAssertFalse(applied);
        XCTAssertEqual(output, sourceImage);

        // 处理器原样返回输入图（未产生新图）：视为未嵌入成功
        config.imageWatermarkHandler = ^UIImage * _Nullable(UIImage *image, NSDictionary<NSString *, id> *metadata) {
            return image;
        };
        applied = YES;
        output = AliyunOSSApplyImageWatermarkWithResult(sourceImage, @"dir/a.jpg", nil, &applied);
        XCTAssertFalse(applied);
        XCTAssertEqual(output, sourceImage);

        // 处理器抛异常：回退原图，标记失败
        config.imageWatermarkHandler = ^UIImage * _Nullable(UIImage *image, NSDictionary<NSString *, id> *metadata) {
            @throw [NSException exceptionWithName:@"Test" reason:@"embed failed" userInfo:nil];
        };
        applied = YES;
        output = AliyunOSSApplyImageWatermarkWithResult(sourceImage, @"dir/a.jpg", nil, &applied);
        XCTAssertFalse(applied);
        XCTAssertEqual(output, sourceImage);

        // 成功返回新图：标记成功，且处理器收到的元数据使用最终带 -WM 的名称
        UIImage *replacementImage = [self _testSolidImageWithSize:CGSizeMake(8, 8) color:[UIColor redColor]];
        __block NSDictionary<NSString *, id> *capturedMetadata = nil;
        config.imageWatermarkHandler = ^UIImage * _Nullable(UIImage *image, NSDictionary<NSString *, id> *metadata) {
            capturedMetadata = [metadata copy];
            return replacementImage;
        };
        applied = NO;
        output = AliyunOSSApplyImageWatermarkWithResult(sourceImage, @"dir/a-ANN-WM.jpg", @"-ANN-WM", &applied);
        XCTAssertTrue(applied);
        XCTAssertNotEqual(output, sourceImage);
        XCTAssertEqualObjects(capturedMetadata[@"objectKey"], @"dir/a-ANN-WM.jpg");
        XCTAssertEqualObjects(capturedMetadata[@"nameFlag"], @"-ANN-WM");
    } @finally {
        config.imageWatermarkHandler = oldHandler;
    }
}

- (UIImage *)_testSolidImageWithSize:(CGSize)size color:(UIColor *)color {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1.0;
    format.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext * _Nonnull context) {
        [color setFill];
        UIRectFill((CGRect){CGPointZero, size});
    }];
}

@end
