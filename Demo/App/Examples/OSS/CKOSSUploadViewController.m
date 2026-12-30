//
//  CKOSSUploadViewController.m
//  AliyunOSSKitDemo
//

#import "CKOSSUploadViewController.h"
#import "CKDemoTheme.h"
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#import <AliyunOSSKit/AliyunOSSConfiguration.h>
#import <AliyunOSSKit/AliyunOSSManager.h>
#import <AliyunOSSKit/AliyunOSSFileRequest.h>
#import <AliyunOSSKit/OSSProviderManager.h>

/// 凭证仅存于 Demo 本地 UserDefaults，方便调试；请勿使用生产密钥。
static NSString * const kCKOSSAccessKeyId   = @"CKDemoOSSAccessKeyId";
static NSString * const kCKOSSSecretKeyId   = @"CKDemoOSSSecretKeyId";
static NSString * const kCKOSSEndpoint      = @"CKDemoOSSEndpoint";
static NSString * const kCKOSSPrivateBucket = @"CKDemoOSSPrivateBucket";
static NSString * const kCKOSSPublicBaseURL = @"CKDemoOSSPublicBaseURL";
static NSString * const kCKOSSUploadFolder  = @"CKDemoOSSUploadFolder";
static NSString * const kCKOSSDefaultUploadFolder = @"AppUpload/Demo";

/// 规范化上传目录：去掉首尾空白与多余斜杠，空值回退默认目录；oss objectKey 不能以 '/' 开头。
static NSString *CKNormalizeUploadFolder(NSString * _Nullable folder) {
    NSString *value = [(folder ?: @"") stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (NSString *part in [value componentsSeparatedByString:@"/"]) {
        if (part.length > 0) {
            [parts addObject:part];
        }
    }
    NSString *normalized = [parts componentsJoinedByString:@"/"];
    return normalized.length > 0 ? normalized : kCKOSSDefaultUploadFolder;
}

@interface CKOSSUploadViewController () <PHPickerViewControllerDelegate,
                                          UIDocumentPickerDelegate,
                                          UITextFieldDelegate>

@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) NSMutableDictionary<NSString *, UITextField *> *textFields;
@property (nonatomic, strong) UILabel *configStatusLabel;
@property (nonatomic, strong) UILabel *pickInfoLabel;
@property (nonatomic, strong) UIScrollView *thumbScrollView;
@property (nonatomic, strong) UIButton *uploadButton;
@property (nonatomic, strong) UIProgressView *progressView;
@property (nonatomic, strong) UILabel *progressLabel;
@property (nonatomic, strong) UITextView *resultView;
@property (nonatomic, strong) UIButton *pasteboardButton;

@property (nonatomic, strong) NSMutableArray<UIImage *> *images;
@property (nonatomic, strong) NSMutableArray<NSURL *> *fileURLs;
@property (nonatomic, copy) NSArray<NSString *> *uploadedURLs;
@property (nonatomic, assign) CGFloat lastThumbLayoutWidth;

@end

@implementation CKOSSUploadViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"OSS 上传演示";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.backgroundColor = [CKDemoTheme pageBackgroundColor];
    self.images = [NSMutableArray array];
    self.fileURLs = [NSMutableArray array];
    self.textFields = [NSMutableDictionary dictionary];

    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                      target:self
                                                      action:@selector(onDone)];

    // 组件注入的宿主账号信息（凭证由下方表单注入）
    [self installHostAccountProviders];

    UIScrollView *scrollView = [[UIScrollView alloc] initWithFrame:CGRectZero];
    scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    scrollView.alwaysBounceVertical = YES;
    scrollView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.view addSubview:scrollView];
    self.scrollView = scrollView;

    UIStackView *contentStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        [self makeIntroCard],
        [self makeConfigCard],
        [self makePickCard],
        [self makeUploadCard],
        [self makeResultCard],
    ]];
    contentStack.axis = UILayoutConstraintAxisVertical;
    contentStack.alignment = UIStackViewAlignmentFill;
    contentStack.spacing = 12;
    contentStack.translatesAutoresizingMaskIntoConstraints = NO;
    [scrollView addSubview:contentStack];

    NSLayoutConstraint *fullWidth = [contentStack.widthAnchor
        constraintEqualToAnchor:scrollView.frameLayoutGuide.widthAnchor constant:-CKDemoPageInset * 2];
    fullWidth.priority = UILayoutPriorityDefaultHigh;

    [NSLayoutConstraint activateConstraints:@[
        [scrollView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [contentStack.topAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.topAnchor constant:12],
        [contentStack.bottomAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.bottomAnchor constant:-28],
        [contentStack.centerXAnchor constraintEqualToAnchor:scrollView.frameLayoutGuide.centerXAnchor],
        [contentStack.leadingAnchor constraintGreaterThanOrEqualToAnchor:scrollView.frameLayoutGuide.leadingAnchor
                                                              constant:CKDemoPageInset],
        [contentStack.trailingAnchor constraintLessThanOrEqualToAnchor:scrollView.frameLayoutGuide.trailingAnchor
                                                              constant:-CKDemoPageInset],
        [contentStack.widthAnchor constraintLessThanOrEqualToConstant:720],
        fullWidth,
    ]];

    [self loadFieldsFromDefaults];
    [self applyConfigFromFields];
    [self refreshConfigStatus];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat thumbWidth = CGRectGetWidth(self.thumbScrollView.bounds);
    if (thumbWidth > 1.0 && fabs(thumbWidth - self.lastThumbLayoutWidth) > 0.5) {
        self.lastThumbLayoutWidth = thumbWidth;
        [self reloadSelectionUI];
    }
}

#pragma mark - 卡片构建

- (UIView *)makeIntroCard {
    UIView *badge = [CKDemoTheme iconBadgeWithSymbolName:@"cloud.fill"
                                                   color:[UIColor systemPurpleColor]
                                                    size:44];

    UILabel *titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    titleLabel.text = @"阿里云 OSS 上传";
    titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    titleLabel.textColor = [UIColor labelColor];

    UILabel *tipLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    tipLabel.text = @"填入 OSS 凭证 → 选择图片/文件 → 上传并查看可访问地址。凭证只保存在本 Demo 的 UserDefaults，请勿使用生产密钥。";
    tipLabel.font = [CKDemoTheme captionFont];
    tipLabel.textColor = [CKDemoTheme secondaryTextColor];
    tipLabel.numberOfLines = 0;

    UIStackView *titleStack = [[UIStackView alloc] initWithArrangedSubviews:@[titleLabel, tipLabel]];
    titleStack.axis = UILayoutConstraintAxisVertical;
    titleStack.alignment = UIStackViewAlignmentFill;
    titleStack.spacing = 4;

    UIStackView *topRow = [[UIStackView alloc] initWithArrangedSubviews:@[badge, titleStack]];
    topRow.axis = UILayoutConstraintAxisHorizontal;
    topRow.alignment = UIStackViewAlignmentTop;
    topRow.spacing = 12;

    self.configStatusLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.configStatusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.configStatusLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    self.configStatusLabel.numberOfLines = 0;

    UIView *statusWrapper = [[UIView alloc] initWithFrame:CGRectZero];
    statusWrapper.translatesAutoresizingMaskIntoConstraints = NO;
    statusWrapper.backgroundColor = [CKDemoTheme tertiaryFillColor];
    statusWrapper.layer.cornerRadius = 10;
    statusWrapper.layer.cornerCurve = kCACornerCurveContinuous;
    [statusWrapper addSubview:self.configStatusLabel];
    [NSLayoutConstraint activateConstraints:@[
        [self.configStatusLabel.topAnchor constraintEqualToAnchor:statusWrapper.topAnchor constant:8],
        [self.configStatusLabel.bottomAnchor constraintEqualToAnchor:statusWrapper.bottomAnchor constant:-8],
        [self.configStatusLabel.leadingAnchor constraintEqualToAnchor:statusWrapper.leadingAnchor constant:10],
        [self.configStatusLabel.trailingAnchor constraintEqualToAnchor:statusWrapper.trailingAnchor constant:-10],
    ]];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[topRow, statusWrapper]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 12;
    return [CKDemoTheme cardWithContentView:stack];
}

- (UIView *)makeConfigCard {
    UIStackView *header = [CKDemoTheme cardHeaderWithTitle:@"① 注入 OSS 凭证"
                                                symbolName:@"key.fill"
                                              trailingView:nil];

    NSArray<NSDictionary *> *specs = @[
        @{@"key": kCKOSSAccessKeyId,   @"title": @"AccessKeyId",       @"ph": @"<AccessKeyId>",                       @"secure": @NO},
        @{@"key": kCKOSSSecretKeyId,   @"title": @"AccessKey Secret",  @"ph": @"<SecretKeyId>",                       @"secure": @YES},
        @{@"key": kCKOSSEndpoint,      @"title": @"Endpoint",          @"ph": @"https://oss-cn-hangzhou.aliyuncs.com", @"secure": @NO},
        @{@"key": kCKOSSPrivateBucket, @"title": @"Private Bucket",    @"ph": @"<bucket>",                            @"secure": @NO},
        @{@"key": kCKOSSPublicBaseURL, @"title": @"公网域名 (BaseURL)", @"ph": @"https://<public-domain>",             @"secure": @NO},
        @{@"key": kCKOSSUploadFolder,  @"title": @"上传目录",          @"ph": kCKOSSDefaultUploadFolder,              @"secure": @NO},
    ];

    UIStackView *fieldsStack = [[UIStackView alloc] initWithArrangedSubviews:@[]];
    fieldsStack.axis = UILayoutConstraintAxisVertical;
    fieldsStack.alignment = UIStackViewAlignmentFill;
    fieldsStack.spacing = 12;

    for (NSDictionary *spec in specs) {
        NSString *key = spec[@"key"];

        UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
        label.text = spec[@"title"];
        label.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
        label.textColor = [CKDemoTheme secondaryTextColor];

        UITextField *field = [CKDemoTheme textFieldWithPlaceholder:spec[@"ph"]];
        field.secureTextEntry = [spec[@"secure"] boolValue];
        field.returnKeyType = UIReturnKeyDone;
        field.delegate = self;
        self.textFields[key] = field;

        UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[label, field]];
        row.axis = UILayoutConstraintAxisVertical;
        row.alignment = UIStackViewAlignmentFill;
        row.spacing = 5;
        [fieldsStack addArrangedSubview:row];
    }

    UIButton *save = [CKDemoTheme buttonWithTitle:@"保存配置并初始化客户端"
                                       symbolName:@"checkmark.circle.fill"
                                            style:CKDemoButtonStylePrimary];
    [save addTarget:self action:@selector(onSaveConfig) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[header, fieldsStack, save]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 14;
    return [CKDemoTheme cardWithContentView:stack];
}

- (UIView *)makePickCard {
    UIStackView *header = [CKDemoTheme cardHeaderWithTitle:@"② 选择要上传的内容"
                                                symbolName:@"photo.on.rectangle.angled"
                                              trailingView:nil];

    UIButton *pickImage = [CKDemoTheme softButtonWithTitle:@"选择图片"
                                                symbolName:@"photo.badge.plus"
                                                 tintColor:[UIColor systemIndigoColor]];
    [pickImage addTarget:self action:@selector(onPickImages) forControlEvents:UIControlEventTouchUpInside];

    UIButton *pickFile = [CKDemoTheme softButtonWithTitle:@"选择文件"
                                               symbolName:@"folder.badge.plus"
                                                tintColor:[UIColor systemTealColor]];
    [pickFile addTarget:self action:@selector(onPickFiles) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *buttons = [[UIStackView alloc] initWithArrangedSubviews:@[pickImage, pickFile]];
    buttons.axis = UILayoutConstraintAxisHorizontal;
    buttons.alignment = UIStackViewAlignmentFill;
    buttons.distribution = UIStackViewDistributionFillEqually;
    buttons.spacing = 10;

    self.pickInfoLabel = [CKDemoTheme captionLabelWithText:@"已选 0 张图片，0 个文件"];
    self.pickInfoLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];

    self.thumbScrollView = [[UIScrollView alloc] initWithFrame:CGRectZero];
    self.thumbScrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.thumbScrollView.backgroundColor = [CKDemoTheme tertiaryFillColor];
    self.thumbScrollView.layer.cornerRadius = 10;
    self.thumbScrollView.layer.cornerCurve = kCACornerCurveContinuous;
    self.thumbScrollView.clipsToBounds = YES;
    self.thumbScrollView.showsHorizontalScrollIndicator = NO;
    [self.thumbScrollView.heightAnchor constraintEqualToConstant:76].active = YES;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[header, buttons, self.pickInfoLabel, self.thumbScrollView]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 12;
    return [CKDemoTheme cardWithContentView:stack];
}

- (UIView *)makeUploadCard {
    UIStackView *header = [CKDemoTheme cardHeaderWithTitle:@"③ 上传到阿里云 OSS"
                                                symbolName:@"arrow.up.circle.fill"
                                              trailingView:nil];

    self.uploadButton = [CKDemoTheme buttonWithTitle:@"开始上传"
                                          symbolName:@"arrow.up.circle.fill"
                                               style:CKDemoButtonStyleSuccess];
    [self.uploadButton addTarget:self action:@selector(onUpload) forControlEvents:UIControlEventTouchUpInside];
    self.uploadButton.configurationUpdateHandler = ^(UIButton *btn) {
        btn.alpha = btn.enabled ? 1.0 : (btn.configuration.showsActivityIndicator ? 0.9 : 0.5);
    };
    [self.uploadButton setNeedsUpdateConfiguration];

    self.progressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.progressView.translatesAutoresizingMaskIntoConstraints = NO;
    self.progressView.progress = 0;
    self.progressView.trackTintColor = [UIColor systemGray5Color];
    self.progressView.progressTintColor = [UIColor systemGreenColor];
    self.progressView.layer.cornerRadius = 3;
    self.progressView.clipsToBounds = YES;
    [self.progressView.heightAnchor constraintEqualToConstant:6].active = YES;

    self.progressLabel = [CKDemoTheme captionLabelWithText:@"等待上传"];
    self.progressLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[header, self.uploadButton, self.progressView, self.progressLabel]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 12;
    return [CKDemoTheme cardWithContentView:stack];
}

- (UIView *)makeResultCard {
    UIStackView *header = [CKDemoTheme cardHeaderWithTitle:@"④ 上传后的可访问地址"
                                                symbolName:@"link"
                                              trailingView:nil];

    self.resultView = [[UITextView alloc] initWithFrame:CGRectZero];
    self.resultView.translatesAutoresizingMaskIntoConstraints = NO;
    self.resultView.font = [CKDemoTheme monoFontOfSize:11];
    self.resultView.backgroundColor = [CKDemoTheme tertiaryFillColor];
    self.resultView.layer.cornerRadius = 10;
    self.resultView.layer.cornerCurve = kCACornerCurveContinuous;
    self.resultView.textContainerInset = UIEdgeInsetsMake(10, 10, 10, 10);
    self.resultView.textContainer.lineFragmentPadding = 0;
    self.resultView.editable = NO;
    self.resultView.selectable = YES;
    self.resultView.alwaysBounceVertical = YES;
    self.resultView.text = @"上传成功后，这里逐行显示外网地址（publicBucketBaseURL + objectKey）。";
    self.resultView.textColor = [CKDemoTheme secondaryTextColor];
    [self.resultView.heightAnchor constraintEqualToConstant:150].active = YES;

    self.pasteboardButton = [CKDemoTheme buttonWithTitle:@"复制全部地址"
                                             symbolName:@"doc.on.doc"
                                                  style:CKDemoButtonStyleSecondary];
    self.pasteboardButton.enabled = NO;
    [self.pasteboardButton addTarget:self action:@selector(onCopyAll) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[header, self.resultView, self.pasteboardButton]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 12;
    return [CKDemoTheme cardWithContentView:stack];
}

#pragma mark - 配置

- (void)installHostAccountProviders {
    AliyunOSSConfiguration *cfg = [AliyunOSSConfiguration sharedConfiguration];
    cfg.appVersion = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"1.0.0";
    cfg.appBuildNumber = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleVersion"] ?: @"1";
    cfg.companyCodeProvider = ^NSString * { return @"C17"; };
    cfg.userIdProvider = ^NSString * { return @"U18"; };
    cfg.companyIdProvider = ^NSString * { return @"17"; };
}

- (void)loadFieldsFromDefaults {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    self.textFields[kCKOSSAccessKeyId].text = [ud stringForKey:kCKOSSAccessKeyId];
    self.textFields[kCKOSSSecretKeyId].text = [ud stringForKey:kCKOSSSecretKeyId];
    NSString *endpoint = [ud stringForKey:kCKOSSEndpoint];
    self.textFields[kCKOSSEndpoint].text = endpoint.length ? endpoint : @"https://oss-cn-hangzhou.aliyuncs.com";
    self.textFields[kCKOSSPrivateBucket].text = [ud stringForKey:kCKOSSPrivateBucket];
    self.textFields[kCKOSSPublicBaseURL].text = [ud stringForKey:kCKOSSPublicBaseURL];
    NSString *uploadFolder = [ud stringForKey:kCKOSSUploadFolder];
    self.textFields[kCKOSSUploadFolder].text = uploadFolder.length ? uploadFolder : kCKOSSDefaultUploadFolder;
}

- (void)applyConfigFromFields {
    NSString *ak = self.textFields[kCKOSSAccessKeyId].text ?: @"";
    NSString *sk = self.textFields[kCKOSSSecretKeyId].text ?: @"";
    NSString *endpoint = self.textFields[kCKOSSEndpoint].text ?: @"";
    NSString *bucket = self.textFields[kCKOSSPrivateBucket].text ?: @"";
    NSString *baseURL = self.textFields[kCKOSSPublicBaseURL].text ?: @"";

    // 外网前缀结尾不能带 '/'，引擎会自行拼上 '/'，否则地址出现双斜杠
    if ([baseURL hasSuffix:@"/"]) {
        baseURL = [baseURL substringToIndex:baseURL.length - 1];
    }

    AliyunOSSConfiguration *cfg = [AliyunOSSConfiguration sharedConfiguration];
    cfg.accessKeyId = ak.length ? ak : nil;
    cfg.secretKeyId = sk.length ? sk : nil;
    cfg.endpoint = endpoint.length ? endpoint : nil;
    cfg.privateBucketName = bucket.length ? bucket : nil;
    cfg.publicBucketBaseURL = baseURL.length ? baseURL : nil;

    // 配置写回单例后，重新创建 OSSClient（运行期即时生效）
    [[OSSProviderManager sharedManager] universalOSSTokenCredentialProvider];
}

- (void)refreshConfigStatus {
    BOOL ok = [AliyunOSSConfiguration sharedConfiguration].isClientConfigured;
    self.configStatusLabel.text = ok ? @"● 客户端已就绪，可上传"
                                     : @"● 未配置：AccessKeyId / Secret / Endpoint 为必填项";
    self.configStatusLabel.textColor = ok ? [UIColor systemGreenColor] : [UIColor systemOrangeColor];
}

- (void)onSaveConfig {
    [self.view endEditing:YES];
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setObject:self.textFields[kCKOSSAccessKeyId].text ?: @"" forKey:kCKOSSAccessKeyId];
    [ud setObject:self.textFields[kCKOSSSecretKeyId].text ?: @"" forKey:kCKOSSSecretKeyId];
    [ud setObject:self.textFields[kCKOSSEndpoint].text ?: @"" forKey:kCKOSSEndpoint];
    [ud setObject:self.textFields[kCKOSSPrivateBucket].text ?: @"" forKey:kCKOSSPrivateBucket];
    [ud setObject:self.textFields[kCKOSSPublicBaseURL].text ?: @"" forKey:kCKOSSPublicBaseURL];
    NSString *normalizedFolder = CKNormalizeUploadFolder(self.textFields[kCKOSSUploadFolder].text);
    self.textFields[kCKOSSUploadFolder].text = normalizedFolder;
    [ud setObject:normalizedFolder forKey:kCKOSSUploadFolder];
    [ud synchronize];

    [self applyConfigFromFields];
    [self refreshConfigStatus];
    [self showMessage:@"配置已保存" detail:[AliyunOSSConfiguration sharedConfiguration].isClientConfigured
        ? @"客户端已就绪，可继续选择内容并上传。"
        : @"AccessKeyId / Secret / Endpoint 未填全，上传会失败。"];
}

#pragma mark - 选择图片 / 文件

- (void)onPickImages {
    PHPickerConfiguration *config = [[PHPickerConfiguration alloc] init];
    config.filter = [PHPickerFilter imagesFilter];
    config.selectionLimit = 0;  // 0 = 不限制
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
    picker.delegate = self;
    picker.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (results.count == 0) return;

    __weak typeof(self) weakSelf = self;
    for (PHPickerResult *result in results) {
        NSItemProvider *provider = result.itemProvider;
        if ([provider canLoadObjectOfClass:[UIImage class]]) {
            [provider loadObjectOfClass:[UIImage class]
                      completionHandler:^(id object, NSError * _Nullable error) {
                UIImage *image = [object isKindOfClass:[UIImage class]] ? (UIImage *)object : nil;
                if (image) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [weakSelf.images addObject:image];
                        [weakSelf reloadSelectionUI];
                    });
                }
            }];
        }
    }
}

- (void)onPickFiles {
    UIDocumentPickerViewController *picker =
        [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeItem] asCopy:YES];
    picker.allowsMultipleSelection = YES;
    picker.delegate = self;
    picker.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller
didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    [self.fileURLs addObjectsFromArray:urls];
    [self reloadSelectionUI];
}

- (UIButton *)makeRemoveButtonAtPoint:(CGPoint)point tag:(NSInteger)tag action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.frame = CGRectMake(point.x, point.y, 20, 20);
    button.tag = tag;
    button.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.62];
    button.layer.cornerRadius = 10;
    button.tintColor = [UIColor whiteColor];
    button.configuration = nil;
    [button setImage:[UIImage systemImageNamed:@"xmark"] forState:UIControlStateNormal];
    button.imageView.contentMode = UIViewContentModeScaleAspectFit;
    [button setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:9 weight:UIImageSymbolWeightBold]
                           forImageInState:UIControlStateNormal];
    button.accessibilityLabel = @"删除";
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)reloadSelectionUI {
    self.pickInfoLabel.text = [NSString stringWithFormat:@"已选 %lu 张图片，%lu 个文件",
                               (unsigned long)self.images.count, (unsigned long)self.fileURLs.count];
    for (UIView *view in self.thumbScrollView.subviews) {
        [view removeFromSuperview];
    }

    CGFloat viewHeight = MAX(CGRectGetHeight(self.thumbScrollView.bounds), 76);
    CGFloat viewWidth = CGRectGetWidth(self.thumbScrollView.bounds);
    if (self.images.count == 0 && self.fileURLs.count == 0) {
        UILabel *placeholder = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, viewWidth, viewHeight)];
        placeholder.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        placeholder.text = @"选择图片或文件后显示在这里";
        placeholder.font = [CKDemoTheme captionFont];
        placeholder.textColor = [UIColor tertiaryLabelColor];
        placeholder.textAlignment = NSTextAlignmentCenter;
        [self.thumbScrollView addSubview:placeholder];
        self.thumbScrollView.contentSize = CGSizeMake(MAX(viewWidth, 1), viewHeight);
        return;
    }

    CGFloat x = 8;
    CGFloat itemY = 8;
    CGFloat itemSize = 60;

    for (NSUInteger i = 0; i < self.images.count; i++) {
        UIImageView *thumb = [[UIImageView alloc] initWithFrame:CGRectMake(x, itemY, itemSize, itemSize)];
        thumb.image = self.images[i];
        thumb.contentMode = UIViewContentModeScaleAspectFill;
        thumb.clipsToBounds = YES;
        thumb.layer.cornerRadius = 9;
        thumb.layer.cornerCurve = kCACornerCurveContinuous;
        thumb.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
        thumb.layer.borderColor = [[UIColor separatorColor] colorWithAlphaComponent:0.5].CGColor;
        thumb.backgroundColor = [UIColor systemGray5Color];
        [self.thumbScrollView addSubview:thumb];

        UIButton *remove = [self makeRemoveButtonAtPoint:CGPointMake(x + itemSize - 16, itemY - 4)
                                                     tag:(NSInteger)i
                                                  action:@selector(onRemoveImage:)];
        [self.thumbScrollView addSubview:remove];
        x += itemSize + 10;
    }

    for (NSUInteger i = 0; i < self.fileURLs.count; i++) {
        NSURL *url = self.fileURLs[i];
        UIView *chip = [[UIView alloc] initWithFrame:CGRectMake(x, itemY, 104, itemSize)];
        chip.backgroundColor = [UIColor systemGray5Color];
        chip.layer.cornerRadius = 9;
        chip.layer.cornerCurve = kCACornerCurveContinuous;

        UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"doc.fill"]];
        icon.frame = CGRectMake(8, 10, 18, 18);
        icon.tintColor = [UIColor secondaryLabelColor];
        [chip addSubview:icon];

        UILabel *name = [[UILabel alloc] initWithFrame:CGRectMake(8, 30, 88, 26)];
        name.numberOfLines = 2;
        name.font = [UIFont systemFontOfSize:10 weight:UIFontWeightMedium];
        name.textColor = [UIColor labelColor];
        name.lineBreakMode = NSLineBreakByTruncatingMiddle;
        name.text = url.lastPathComponent;
        [chip addSubview:name];
        [self.thumbScrollView addSubview:chip];

        UIButton *remove = [self makeRemoveButtonAtPoint:CGPointMake(x + 104 - 16, itemY - 4)
                                                     tag:(NSInteger)i
                                                  action:@selector(onRemoveFile:)];
        [self.thumbScrollView addSubview:remove];
        x += 104 + 10;
    }
    self.thumbScrollView.contentSize = CGSizeMake(MAX(x + 6, viewWidth), viewHeight);
}

- (void)onRemoveImage:(UIButton *)sender {
    if (sender.tag >= 0 && (NSUInteger)sender.tag < self.images.count) {
        [self.images removeObjectAtIndex:(NSUInteger)sender.tag];
        [self reloadSelectionUI];
    }
}

- (void)onRemoveFile:(UIButton *)sender {
    if (sender.tag >= 0 && (NSUInteger)sender.tag < self.fileURLs.count) {
        [self.fileURLs removeObjectAtIndex:(NSUInteger)sender.tag];
        [self reloadSelectionUI];
    }
}

#pragma mark - 上传

- (void)setUploading:(BOOL)uploading {
    self.uploadButton.enabled = !uploading;
    UIButtonConfiguration *config = [self.uploadButton.configuration copy];
    config.showsActivityIndicator = uploading;
    config.title = uploading ? @"上传中…" : @"开始上传";
    config.image = uploading ? nil : [UIImage systemImageNamed:@"arrow.up.circle.fill"];
    self.uploadButton.configuration = config;
    [self.uploadButton setNeedsUpdateConfiguration];
}

- (void)onUpload {
    [self.view endEditing:YES];
    [self applyConfigFromFields];
    [self refreshConfigStatus];

    if (![AliyunOSSConfiguration sharedConfiguration].isClientConfigured) {
        [self showMessage:@"无法上传" detail:@"请先在上方填入 AccessKeyId / Secret / Endpoint 并保存配置。"];
        return;
    }
    if (self.images.count == 0 && self.fileURLs.count == 0) {
        [self showMessage:@"无法上传" detail:@"请先选择至少一张图片或一个文件。"];
        return;
    }

    AliyunOSSFileRequest *request = [[AliyunOSSFileRequest alloc] init];
    NSString *baseFolder = CKNormalizeUploadFolder(self.textFields[kCKOSSUploadFolder].text);
    if (self.images.count) {
        request.imageArr = self.images.copy;
        // objectKey 不能以 '/' 开头，否则 OSS 报 Object key invalid
        request.imageFolder = [baseFolder stringByAppendingPathComponent:@"Images"];
    }
    if (self.fileURLs.count) {
        request.fileArr = self.fileURLs.copy;
        request.fileFolder = [baseFolder stringByAppendingPathComponent:@"Files"];
    }

    [self setUploading:YES];
    self.pasteboardButton.enabled = NO;
    self.progressView.progress = 0;
    self.progressLabel.text = @"上传中…";
    self.resultView.textColor = [CKDemoTheme secondaryTextColor];
    self.resultView.text = @"上传中，请稍候…";

    __weak typeof(self) weakSelf = self;
    [[AliyunOSSManager sharedManager] uploadV2:request
        progress:^(float progress, NSUInteger completed, NSUInteger total,
                   int64_t uploadedBytes, int64_t allBytes) {
            dispatch_async(dispatch_get_main_queue(), ^{
                weakSelf.progressView.progress = progress;
                weakSelf.progressLabel.text = [NSString stringWithFormat:@"%.0f%%  (%lu/%lu)",
                                               progress * 100, (unsigned long)completed, (unsigned long)total];
            });
        }
        success:^(NSArray<NSString *> *imagesArr,
                  NSArray<NSArray<NSString *> *> *hybridArr,
                  NSArray<NSString *> *filesArr,
                  NSArray<NSString *> *vediosArr,
                  NSArray<NSString *> *totalFileArr) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) self = weakSelf;
                if (!self) return;
                [self setUploading:NO];
                self.progressView.progress = 1;
                self.progressLabel.text = [NSString stringWithFormat:@"完成，共 %lu 个地址",
                                           (unsigned long)totalFileArr.count];
                self.uploadedURLs = totalFileArr ?: @[];
                self.pasteboardButton.enabled = self.uploadedURLs.count > 0;
                [self renderResult];
            });
        }
        failure:^(NSArray<NSString *> *failedURLs,
                  NSArray<NSError *> *errors,
                  NSArray<NSString *> *partialSuccessURLs) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) self = weakSelf;
                if (!self) return;
                [self setUploading:NO];
                NSMutableString *text = [NSMutableString stringWithString:@"上传失败：\n"];
                for (NSError *error in errors ?: @[]) {
                    [text appendFormat:@"· %@\n", error.localizedDescription];
                }
                if (partialSuccessURLs.count) {
                    [text appendFormat:@"\n部分成功 %lu 个：\n", (unsigned long)partialSuccessURLs.count];
                    for (NSString *url in partialSuccessURLs) {
                        [text appendFormat:@"%@\n", url];
                    }
                }
                self.resultView.textColor = [UIColor systemRedColor];
                self.resultView.text = text;
                self.uploadedURLs = partialSuccessURLs ?: @[];
                self.pasteboardButton.enabled = self.uploadedURLs.count > 0;
            });
        }];
}

- (void)renderResult {
    if (self.uploadedURLs.count == 0) {
        self.resultView.text = @"本次没有产生成功地址。";
        return;
    }
    NSMutableString *text = [NSMutableString stringWithFormat:@"上传成功，共 %lu 个地址：\n\n",
                             (unsigned long)self.uploadedURLs.count];
    for (NSString *url in self.uploadedURLs) {
        [text appendFormat:@"%@\n", url];
    }
    self.resultView.textColor = [UIColor labelColor];
    self.resultView.text = text;
}

#pragma mark - 操作

- (void)onCopyAll {
    if (self.uploadedURLs.count == 0) {
        CKDemoShowToast(self.view, @"暂无可复制地址，请先完成上传");
        return;
    }
    [UIPasteboard generalPasteboard].string = [self.uploadedURLs componentsJoinedByString:@"\n"];
    CKDemoShowToast(self.view, [NSString stringWithFormat:@"已复制 %lu 个地址",
                                (unsigned long)self.uploadedURLs.count]);
}

- (void)onDone {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)showMessage:(NSString *)title detail:(NSString *)detail {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:detail
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - UITextFieldDelegate

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

@end