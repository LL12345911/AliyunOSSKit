//
//  CKDemoDetailViewController.m
//  AliyunOSSKitDemo
//

#import "CKDemoDetailViewController.h"
#import "CKDemoTheme.h"

@interface CKDemoDetailViewController ()

@property (nonatomic, strong) CKDemoItem *item;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIView *containerView;
@property (nonatomic, strong) UILabel *runPlaceholderLabel;
@property (nonatomic, strong) UIButton *resultCopyButton;
@property (nonatomic, copy) NSString *resultCopyText;
@property (nonatomic, strong) UITextView *codeView;
@property (nonatomic, strong) NSLayoutConstraint *codeHeightConstraint;
@property (nonatomic, strong) NSLayoutConstraint *resultHeightConstraint;
@property (nonatomic, assign) CGFloat lastCodeLayoutWidth;

@end

@implementation CKDemoDetailViewController

- (instancetype)initWithItem:(CKDemoItem *)item {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _item = item;
        self.title = item.title;
    }
    return self;
}

// 满足父类 designated initializer 要求（本类应始终用 initWithItem: 构造）
- (instancetype)initWithNibName:(NSString *)nibNameOrNil bundle:(NSBundle *)nibBundleOrNil {
    self = [super initWithNibName:nibNameOrNil bundle:nibBundleOrNil];
    if (self) {
        _item = nil;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [CKDemoTheme pageBackgroundColor];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;

    UIScrollView *scrollView = [[UIScrollView alloc] initWithFrame:CGRectZero];
    scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    scrollView.alwaysBounceVertical = YES;
    scrollView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.view addSubview:scrollView];
    self.scrollView = scrollView;

    UIStackView *contentStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        [self makeSummaryCard],
        [self makeCodeCard],
        [self makeRunCard],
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
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat width = CGRectGetWidth(self.codeView.bounds);
    if (width > 1.0 && fabs(width - self.lastCodeLayoutWidth) > 0.5) {
        self.lastCodeLayoutWidth = width;
        [self updateCodeHeightForWidth:width];
    }
}

#pragma mark - 卡片构建

- (UIView *)makeSummaryCard {
    UIColor *color = [CKDemoTheme colorForSubspec:self.item.subspec];
    UIView *badge = [CKDemoTheme iconBadgeWithSymbolName:[CKDemoTheme symbolForSubspec:self.item.subspec]
                                                   color:color
                                                    size:48];

    UILabel *titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    titleLabel.text = self.item.title;
    titleLabel.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
    titleLabel.textColor = [UIColor labelColor];
    titleLabel.numberOfLines = 0;

    UILabel *tagLabel = [CKDemoTheme pillLabelWithText:self.item.subspec color:color];

    UIStackView *titleStack = [[UIStackView alloc] initWithArrangedSubviews:@[titleLabel, tagLabel]];
    titleStack.axis = UILayoutConstraintAxisVertical;
    titleStack.alignment = UIStackViewAlignmentLeading;
    titleStack.spacing = 8;

    UIStackView *topRow = [[UIStackView alloc] initWithArrangedSubviews:@[badge, titleStack]];
    topRow.axis = UILayoutConstraintAxisHorizontal;
    topRow.alignment = UIStackViewAlignmentTop;
    topRow.spacing = 14;

    UILabel *summaryLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    summaryLabel.text = self.item.summary;
    summaryLabel.font = [UIFont systemFontOfSize:14];
    summaryLabel.textColor = [CKDemoTheme secondaryTextColor];
    summaryLabel.numberOfLines = 0;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[topRow, summaryLabel]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 14;
    return [CKDemoTheme cardWithContentView:stack];
}

- (UIButton *)makeCompactQuietButtonWithTitle:(NSString *)title
                                      symbol:(NSString *)symbol
                                      action:(SEL)action {
    UIButton *button = [CKDemoTheme buttonWithTitle:title symbolName:symbol style:CKDemoButtonStyleQuiet];
    UIButtonConfiguration *config = [button.configuration copy];
    config.contentInsets = NSDirectionalEdgeInsetsMake(6, 8, 6, 8);
    config.preferredSymbolConfigurationForImage =
        [UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold];
    config.titleTextAttributesTransformer =
        ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *attributes) {
            NSMutableDictionary<NSAttributedStringKey, id> *result = [attributes mutableCopy];
            result[NSFontAttributeName] = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
            return result;
        };
    button.configuration = config;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (UIButton *)makeCopyCodeButton {
    return [self makeCompactQuietButtonWithTitle:@"复制" symbol:@"doc.on.doc" action:@selector(onCopyCode)];
}

- (UIView *)makeCodeCard {
    UIStackView *header = [CKDemoTheme cardHeaderWithTitle:@"示例代码"
                                                symbolName:@"chevron.left.forwardslash.chevron.right"
                                              trailingView:[self makeCopyCodeButton]];

    UITextView *codeView = [[UITextView alloc] initWithFrame:CGRectZero];
    codeView.translatesAutoresizingMaskIntoConstraints = NO;
    codeView.editable = NO;
    codeView.selectable = YES;
    codeView.scrollEnabled = NO;
    codeView.showsVerticalScrollIndicator = YES;
    codeView.backgroundColor = [CKDemoTheme tertiaryFillColor];
    codeView.layer.cornerRadius = 10;
    codeView.layer.cornerCurve = kCACornerCurveContinuous;
    codeView.textContainerInset = UIEdgeInsetsMake(12, 12, 12, 12);
    codeView.textContainer.lineFragmentPadding = 0;
    codeView.textColor = [UIColor labelColor];

    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.lineSpacing = 3;
    paragraph.lineBreakMode = NSLineBreakByClipping;
    codeView.attributedText = [[NSAttributedString alloc] initWithString:self.item.code ?: @"" attributes:@{
        NSFontAttributeName: [CKDemoTheme monoFontOfSize:12],
        NSForegroundColorAttributeName: [UIColor labelColor],
        NSParagraphStyleAttributeName: paragraph,
    }];
    self.codeHeightConstraint = [codeView.heightAnchor constraintEqualToConstant:240];
    self.codeHeightConstraint.active = YES;
    self.codeView = codeView;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[header, codeView]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 10;
    return [CKDemoTheme cardWithContentView:stack];
}

- (void)updateCodeHeightForWidth:(CGFloat)width {
    CGFloat contentHeight = [self.codeView sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height;
    CGFloat maxHeight = 420;
    CGFloat visibleHeight = MIN(MAX(contentHeight, 120), maxHeight);
    self.codeHeightConstraint.constant = visibleHeight;
    self.codeView.scrollEnabled = contentHeight > maxHeight + 0.5;
    self.codeView.showsVerticalScrollIndicator = self.codeView.scrollEnabled;
}

- (UIView *)makeRunCard {
    UIButton *copyResult = self.item.runnable
        ? [self makeCompactQuietButtonWithTitle:@"复制结果"
                                         symbol:@"doc.on.doc"
                                         action:@selector(onCopyResult)]
        : nil;
    copyResult.enabled = NO;
    self.resultCopyButton = copyResult;
    self.resultCopyText = @"";

    UIStackView *header = [CKDemoTheme cardHeaderWithTitle:@"运行示例"
                                                symbolName:@"play.circle.fill"
                                              trailingView:copyResult];

    UILabel *hintLabel = [CKDemoTheme captionLabelWithText:self.item.runnable
        ? @"点击按钮运行上方示例，结果会显示在下方"
        : @"该组件需注入密钥 / 权限 / 宿主数据，请参考上方代码接入"];

    UIButton *runButton = self.item.runnable
        ? [CKDemoTheme buttonWithTitle:@"试一下" symbolName:@"play.fill" style:CKDemoButtonStylePrimary]
        : [CKDemoTheme buttonWithTitle:@"仅代码演示（需真实环境）" symbolName:@"lock.fill" style:CKDemoButtonStyleSecondary];
    runButton.enabled = self.item.runnable;
    [runButton addTarget:self action:@selector(onRun) forControlEvents:UIControlEventTouchUpInside];

    UIView *container = [[UIView alloc] initWithFrame:CGRectZero];
    container.translatesAutoresizingMaskIntoConstraints = NO;
    container.backgroundColor = [CKDemoTheme tertiaryFillColor];
    container.layer.cornerRadius = 10;
    container.layer.cornerCurve = kCACornerCurveContinuous;
    container.clipsToBounds = YES;
    self.resultHeightConstraint = [container.heightAnchor constraintEqualToConstant:126];
    self.resultHeightConstraint.active = YES;
    self.containerView = container;

    UILabel *placeholder = [[UILabel alloc] initWithFrame:CGRectZero];
    placeholder.translatesAutoresizingMaskIntoConstraints = NO;
    placeholder.text = self.item.runnable ? @"运行结果将显示在这里" : @"当前示例仅展示代码，未提供可运行环境";
    placeholder.font = [CKDemoTheme captionFont];
    placeholder.textColor = [UIColor tertiaryLabelColor];
    placeholder.textAlignment = NSTextAlignmentCenter;
    placeholder.numberOfLines = 0;
    [container addSubview:placeholder];
    [NSLayoutConstraint activateConstraints:@[
        [placeholder.centerXAnchor constraintEqualToAnchor:container.centerXAnchor],
        [placeholder.centerYAnchor constraintEqualToAnchor:container.centerYAnchor],
        [placeholder.leadingAnchor constraintGreaterThanOrEqualToAnchor:container.leadingAnchor constant:16],
        [placeholder.trailingAnchor constraintLessThanOrEqualToAnchor:container.trailingAnchor constant:-16],
    ]];
    self.runPlaceholderLabel = placeholder;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[header, hintLabel, runButton, container]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 12;
    return [CKDemoTheme cardWithContentView:stack];
}

#pragma mark - 操作

- (void)onCopyCode {
    if (self.item.code.length == 0) {
        return;
    }
    [UIPasteboard generalPasteboard].string = self.item.code;
    CKDemoShowToast(self.view, @"已复制示例代码");
}

- (void)onRun {
    if (!self.item.runnable || !self.item.runBlock) {
        return;
    }
    [self.view endEditing:YES];
    for (UIView *view in self.containerView.subviews) {
        if (view != self.runPlaceholderLabel) {
            [view removeFromSuperview];
        }
    }
    self.runPlaceholderLabel.hidden = YES;
    self.containerView.backgroundColor = [CKDemoTheme tertiaryFillColor];
    self.containerView.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    self.containerView.layer.borderColor = [[UIColor separatorColor] colorWithAlphaComponent:0.45].CGColor;
    self.resultCopyButton.enabled = NO;
    self.resultCopyText = @"";
    self.resultHeightConstraint.constant = 126;
    [self.view layoutIfNeeded];

    __weak typeof(self) weakSelf = self;
    self.item.runBlock(weakSelf, self.containerView);
    // 个别示例在运行时重置了容器背景，这里统一恢复结果框样式
    self.containerView.backgroundColor = [CKDemoTheme tertiaryFillColor];
    self.containerView.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    self.containerView.layer.borderColor = [[UIColor separatorColor] colorWithAlphaComponent:0.45].CGColor;
    [self updateResultContainerHeight];
    [weakSelf refreshCopyableResult];
}

/// 按运行结果的实际子视图高度调整结果框，避免自定义示例视图超出父视图范围
- (void)updateResultContainerHeight {
    [self.containerView layoutIfNeeded];
    CGFloat maxY = 0;
    for (UIView *subview in self.containerView.subviews) {
        if (subview == self.runPlaceholderLabel || subview.hidden) {
            continue;
        }
        maxY = MAX(maxY, CGRectGetMaxY(subview.frame));
    }

    CGFloat height = MIN(MAX(126, ceil(maxY + 12)), 420);
    if (fabs(height - self.resultHeightConstraint.constant) > 0.5) {
        self.resultHeightConstraint.constant = height;
        [self.view layoutIfNeeded];
    }
    self.containerView.clipsToBounds = YES;
}

- (void)collectCopyableTextInView:(UIView *)view into:(NSMutableArray<NSString *> *)lines {
    if (!view || view.hidden) {
        return;
    }
    if ([view isKindOfClass:[UILabel class]]) {
        NSString *text = ((UILabel *)view).text;
        if (text.length > 0) {
            [lines addObject:text];
        }
        return;
    }
    if ([view isKindOfClass:[UITextView class]]) {
        NSString *text = ((UITextView *)view).text;
        if (text.length > 0) {
            [lines addObject:text];
        }
        return;
    }
    if ([view isKindOfClass:[UITextField class]]) {
        NSString *text = ((UITextField *)view).text;
        if (text.length > 0) {
            [lines addObject:text];
        }
        return;
    }
    for (UIView *subview in view.subviews) {
        [self collectCopyableTextInView:subview into:lines];
    }
}

- (void)refreshCopyableResult {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    [self collectCopyableTextInView:self.containerView into:lines];
    self.resultCopyText = [lines componentsJoinedByString:@"\n"];
    self.resultCopyButton.enabled = self.resultCopyText.length > 0;
}

- (void)onCopyResult {
    if (self.resultCopyText.length == 0) {
        [self refreshCopyableResult];
    }
    if (self.resultCopyText.length == 0) {
        CKDemoShowToast(self.view, @"当前结果没有可复制的文本");
        return;
    }
    [UIPasteboard generalPasteboard].string = self.resultCopyText;
    CKDemoShowToast(self.view, @"已复制运行结果");
}

@end