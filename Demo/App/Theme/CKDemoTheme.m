//
//  CKDemoTheme.m
//  AliyunOSSKitDemo
//

#import "CKDemoTheme.h"

CGFloat const CKDemoPageInset = 16.0;
CGFloat const CKDemoCardCornerRadius = 16.0;

#pragma mark - 带内边距的胶囊标签

@interface CKDemoPillLabel : UILabel
@property (nonatomic, assign) UIEdgeInsets contentInsets;
@end

@implementation CKDemoPillLabel

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _contentInsets = UIEdgeInsetsMake(4, 10, 4, 10);
        self.numberOfLines = 1;
        self.textAlignment = NSTextAlignmentCenter;
        self.lineBreakMode = NSLineBreakByTruncatingTail;
    }
    return self;
}

- (void)drawTextInRect:(CGRect)rect {
    [super drawTextInRect:UIEdgeInsetsInsetRect(rect, self.contentInsets)];
}

- (CGSize)intrinsicContentSize {
    CGSize textSize = [super intrinsicContentSize];
    return CGSizeMake(textSize.width + self.contentInsets.left + self.contentInsets.right,
                      textSize.height + self.contentInsets.top + self.contentInsets.bottom);
}

- (CGSize)sizeThatFits:(CGSize)size {
    CGSize textSize = [super sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)];
    return CGSizeMake(textSize.width + self.contentInsets.left + self.contentInsets.right,
                      textSize.height + self.contentInsets.top + self.contentInsets.bottom);
}

@end

#pragma mark - 渐变视图

@interface CKDemoGradientView ()
@property (nonatomic, strong) CAGradientLayer *gradientLayer;
@end

@implementation CKDemoGradientView

+ (Class)layerClass {
    return [CAGradientLayer class];
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _gradientLayer = (CAGradientLayer *)self.layer;
        _gradientLayer.startPoint = CGPointMake(0, 0);
        _gradientLayer.endPoint = CGPointMake(1, 1);
        _colors = @[[UIColor systemIndigoColor], [UIColor systemBlueColor]];
    }
    return self;
}

- (void)setColors:(NSArray<UIColor *> *)colors {
    _colors = [colors copy];
    NSMutableArray *cgColors = [NSMutableArray arrayWithCapacity:colors.count];
    for (UIColor *color in colors) {
        [cgColors addObject:(id)color.CGColor];
    }
    self.gradientLayer.colors = cgColors;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.gradientLayer.frame = self.bounds;
}

@end

#pragma mark - 主题

@implementation CKDemoTheme

+ (void)applyGlobalAppearance {
    UINavigationBarAppearance *appearance = [[UINavigationBarAppearance alloc] init];
    [appearance configureWithOpaqueBackground];
    appearance.backgroundColor = [self pageBackgroundColor];
    appearance.shadowColor = [UIColor clearColor];
    appearance.titleTextAttributes = @{
        NSFontAttributeName: [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold],
        NSForegroundColorAttributeName: [UIColor labelColor],
    };
    appearance.largeTitleTextAttributes = @{
        NSFontAttributeName: [UIFont systemFontOfSize:30 weight:UIFontWeightBold],
        NSForegroundColorAttributeName: [UIColor labelColor],
    };

    UINavigationBar *bar = [UINavigationBar appearance];
    bar.standardAppearance = appearance;
    bar.compactAppearance = appearance;
    bar.scrollEdgeAppearance = appearance;
    bar.tintColor = [self accentColor];
}

+ (UIColor *)pageBackgroundColor {
    return [UIColor systemGroupedBackgroundColor];
}

+ (UIColor *)cardBackgroundColor {
    return [UIColor secondarySystemGroupedBackgroundColor];
}

+ (UIColor *)tertiaryFillColor {
    return [UIColor tertiarySystemGroupedBackgroundColor];
}

+ (UIColor *)accentColor {
    return [UIColor systemIndigoColor];
}

+ (UIColor *)secondaryTextColor {
    return [UIColor secondaryLabelColor];
}

+ (UIFont *)titleFont {
    return [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
}

+ (UIFont *)bodyFont {
    return [UIFont systemFontOfSize:14 weight:UIFontWeightRegular];
}

+ (UIFont *)captionFont {
    return [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
}

+ (UIFont *)monoFontOfSize:(CGFloat)size {
    return [UIFont fontWithName:@"Menlo" size:size] ?: [UIFont monospacedSystemFontOfSize:size weight:UIFontWeightRegular];
}

+ (UIView *)cardView {
    UIView *card = [[UIView alloc] initWithFrame:CGRectZero];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = [self cardBackgroundColor];
    card.layer.cornerRadius = CKDemoCardCornerRadius;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    card.layer.borderColor = [[UIColor separatorColor] colorWithAlphaComponent:0.45].CGColor;
    return card;
}

+ (UIView *)cardWithContentView:(UIView *)contentView {
    return [self cardWithContentView:contentView insets:UIEdgeInsetsMake(16, 16, 16, 16)];
}

+ (UIView *)cardWithContentView:(UIView *)contentView insets:(UIEdgeInsets)insets {
    UIView *card = [self cardView];
    contentView.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:contentView];
    [NSLayoutConstraint activateConstraints:@[
        [contentView.topAnchor constraintEqualToAnchor:card.topAnchor constant:insets.top],
        [contentView.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:insets.left],
        [contentView.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-insets.right],
        [contentView.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-insets.bottom],
    ]];
    return card;
}

+ (UIView *)iconBadgeWithSymbolName:(NSString *)symbolName
                              color:(UIColor *)color
                               size:(CGFloat)size {
    UIView *badge = [[UIView alloc] initWithFrame:CGRectZero];
    badge.translatesAutoresizingMaskIntoConstraints = NO;
    badge.backgroundColor = [color colorWithAlphaComponent:0.16];
    badge.layer.cornerRadius = size * 0.28;
    badge.layer.cornerCurve = kCACornerCurveContinuous;
    badge.clipsToBounds = YES;

    UIImageView *imageView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbolName]];
    imageView.translatesAutoresizingMaskIntoConstraints = NO;
    imageView.tintColor = color;
    imageView.contentMode = UIViewContentModeScaleAspectFit;
    imageView.preferredSymbolConfiguration =
        [UIImageSymbolConfiguration configurationWithPointSize:size * 0.44 weight:UIImageSymbolWeightSemibold];
    [badge addSubview:imageView];

    [NSLayoutConstraint activateConstraints:@[
        [badge.widthAnchor constraintEqualToConstant:size],
        [badge.heightAnchor constraintEqualToConstant:size],
        [imageView.centerXAnchor constraintEqualToAnchor:badge.centerXAnchor],
        [imageView.centerYAnchor constraintEqualToAnchor:badge.centerYAnchor],
    ]];
    return badge;
}

+ (UIStackView *)cardHeaderWithTitle:(NSString *)title
                          symbolName:(NSString *)symbolName
                        trailingView:(nullable UIView *)trailingView {
    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbolName]];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.tintColor = [self accentColor];
    icon.contentMode = UIViewContentModeScaleAspectFit;
    icon.preferredSymbolConfiguration =
        [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightSemibold];
    [icon.widthAnchor constraintEqualToConstant:18].active = YES;
    [icon.heightAnchor constraintEqualToConstant:18].active = YES;

    UILabel *label = [self sectionTitleLabelWithText:title];

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[icon, label]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 8;
    row.translatesAutoresizingMaskIntoConstraints = NO;

    if (trailingView) {
        UIView *spacer = [[UIView alloc] initWithFrame:CGRectZero];
        [spacer setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [spacer setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [row addArrangedSubview:spacer];
        [row addArrangedSubview:trailingView];
    }
    return row;
}

+ (UILabel *)sectionTitleLabelWithText:(NSString *)text {
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.text = text;
    label.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    label.textColor = [UIColor labelColor];
    label.numberOfLines = 1;
    return label;
}

+ (UILabel *)captionLabelWithText:(nullable NSString *)text {
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.text = text;
    label.font = [self captionFont];
    label.textColor = [self secondaryTextColor];
    label.numberOfLines = 0;
    return label;
}

+ (UILabel *)pillLabelWithText:(NSString *)text color:(UIColor *)color {
    CKDemoPillLabel *label = [[CKDemoPillLabel alloc] initWithFrame:CGRectZero];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.text = text;
    label.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    label.textColor = color;
    label.backgroundColor = [color colorWithAlphaComponent:0.14];
    label.layer.cornerRadius = 10.5;
    label.clipsToBounds = YES;
    [label setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [label setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    return label;
}

+ (void)configureButtonUpdateHandler:(UIButton *)button {
    button.configurationUpdateHandler = ^(UIButton *btn) {
        btn.alpha = btn.enabled ? 1.0 : 0.5;
    };
    [button setNeedsUpdateConfiguration];
}

+ (NSDictionary<NSAttributedStringKey, id> *(^)(NSDictionary<NSAttributedStringKey, id> *))buttonTitleTransformer {
    return ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *attributes) {
        NSMutableDictionary<NSAttributedStringKey, id> *result = [attributes mutableCopy];
        result[NSFontAttributeName] = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        return result;
    };
}

+ (UIButton *)buttonWithTitle:(NSString *)title
                   symbolName:(nullable NSString *)symbolName
                        style:(CKDemoButtonStyle)style {
    UIButtonConfiguration *config = [UIButtonConfiguration filledButtonConfiguration];
    config.title = title;
    if (symbolName.length > 0) {
        config.image = [UIImage systemImageNamed:symbolName];
        config.imagePadding = 6;
        config.imagePlacement = NSDirectionalRectEdgeLeading;
        config.preferredSymbolConfigurationForImage =
            [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold];
    }
    config.cornerStyle = UIButtonConfigurationCornerStyleMedium;
    config.contentInsets = NSDirectionalEdgeInsetsMake(12, 14, 12, 14);
    config.titleLineBreakMode = NSLineBreakByTruncatingTail;
    config.titleTextAttributesTransformer = [self buttonTitleTransformer];

    switch (style) {
        case CKDemoButtonStyleSuccess:
            config.baseBackgroundColor = [UIColor systemGreenColor];
            config.baseForegroundColor = [UIColor whiteColor];
            break;
        case CKDemoButtonStyleSecondary:
            config.baseBackgroundColor = [UIColor tertiarySystemFillColor];
            config.baseForegroundColor = [UIColor labelColor];
            break;
        case CKDemoButtonStyleQuiet:
            config.baseBackgroundColor = [UIColor clearColor];
            config.baseForegroundColor = [self accentColor];
            break;
        case CKDemoButtonStylePrimary:
        default:
            config.baseBackgroundColor = [self accentColor];
            config.baseForegroundColor = [UIColor whiteColor];
            break;
    }

    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    button.configuration = config;
    [self configureButtonUpdateHandler:button];
    return button;
}

+ (UIButton *)softButtonWithTitle:(NSString *)title
                       symbolName:(nullable NSString *)symbolName
                        tintColor:(UIColor *)tintColor {
    UIButtonConfiguration *config = [UIButtonConfiguration filledButtonConfiguration];
    config.title = title;
    if (symbolName.length > 0) {
        config.image = [UIImage systemImageNamed:symbolName];
        config.imagePadding = 6;
        config.imagePlacement = NSDirectionalRectEdgeLeading;
        config.preferredSymbolConfigurationForImage =
            [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold];
    }
    config.cornerStyle = UIButtonConfigurationCornerStyleMedium;
    config.contentInsets = NSDirectionalEdgeInsetsMake(11, 12, 11, 12);
    config.titleTextAttributesTransformer = [self buttonTitleTransformer];
    config.baseBackgroundColor = [tintColor colorWithAlphaComponent:0.16];
    config.baseForegroundColor = tintColor;

    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    button.configuration = config;
    [self configureButtonUpdateHandler:button];
    return button;
}

+ (UITextField *)textFieldWithPlaceholder:(NSString *)placeholder {
    UITextField *field = [[UITextField alloc] initWithFrame:CGRectZero];
    field.translatesAutoresizingMaskIntoConstraints = NO;
    field.placeholder = placeholder;
    field.font = [UIFont systemFontOfSize:14];
    field.textColor = [UIColor labelColor];
    field.backgroundColor = [self tertiaryFillColor];
    field.layer.cornerRadius = 10;
    field.layer.cornerCurve = kCACornerCurveContinuous;
    field.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    field.layer.borderColor = [[UIColor separatorColor] colorWithAlphaComponent:0.45].CGColor;
    field.clearButtonMode = UITextFieldViewModeWhileEditing;
    field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    field.autocorrectionType = UITextAutocorrectionTypeNo;
    field.spellCheckingType = UITextSpellCheckingTypeNo;

    UIView *leftPadding = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 12, 40)];
    leftPadding.userInteractionEnabled = NO;
    field.leftView = leftPadding;
    field.leftViewMode = UITextFieldViewModeAlways;

    [field.heightAnchor constraintEqualToConstant:42].active = YES;
    return field;
}

+ (UIColor *)colorForSubspec:(NSString *)subspec {
    NSString *value = [subspec lowercaseString] ?: @"";
    if ([value containsString:@"aliyunoss"] || [value containsString:@"oss"]) return [UIColor systemPurpleColor];
    if ([value containsString:@"core"]) return [UIColor systemIndigoColor];
    if ([value containsString:@"web"]) return [UIColor systemBlueColor];
    if ([value containsString:@"alert"] || [value containsString:@"toast"]) return [UIColor systemOrangeColor];
    if ([value containsString:@"statusbar"] || [value containsString:@"hud"]) return [UIColor systemTealColor];
    if ([value containsString:@"popover"] || [value containsString:@"picker"] || [value containsString:@"spotlight"]) {
        return [UIColor systemTealColor];
    }
    if ([value containsString:@"tool"]) return [UIColor systemGreenColor];
    if ([value containsString:@"photo"]) return [UIColor systemPinkColor];
    return [self accentColor];
}

+ (UIColor *)colorForCategoryKey:(NSString *)categoryKey {
    NSString *key = [categoryKey lowercaseString] ?: @"";
    if ([key isEqualToString:@"core"]) return [UIColor systemIndigoColor];
    if ([key isEqualToString:@"uikit"]) return [UIColor systemBlueColor];
    if ([key isEqualToString:@"web"]) return [UIColor systemTealColor];
    if ([key isEqualToString:@"tools"]) return [UIColor systemGreenColor];
    if ([key isEqualToString:@"oss"]) return [UIColor systemPurpleColor];
    if ([key isEqualToString:@"photogrid"]) return [UIColor systemPinkColor];
    return [self accentColor];
}

+ (NSString *)symbolForCategoryKey:(NSString *)categoryKey {
    NSString *key = [categoryKey lowercaseString] ?: @"";
    if ([key isEqualToString:@"core"]) return @"square.stack.3d.up.fill";
    if ([key isEqualToString:@"uikit"]) return @"square.grid.2x2.fill";
    if ([key isEqualToString:@"web"]) return @"globe";
    if ([key isEqualToString:@"tools"]) return @"wrench.and.screwdriver.fill";
    if ([key isEqualToString:@"oss"]) return @"cloud.fill";
    if ([key isEqualToString:@"photogrid"]) return @"photo.on.rectangle.angled";
    return @"shippingbox.fill";
}

+ (NSString *)symbolForSubspec:(NSString *)subspec {
    NSString *value = [subspec lowercaseString] ?: @"";
    if ([value containsString:@"aliyunoss"] || [value containsString:@"oss"]) return @"cloud.fill";
    if ([value containsString:@"core"]) return @"square.stack.3d.up.fill";
    if ([value containsString:@"web"]) return @"globe";
    if ([value containsString:@"alert"]) return @"exclamationmark.triangle.fill";
    if ([value containsString:@"toast"]) return @"text.bubble.fill";
    if ([value containsString:@"statusbar"] || [value containsString:@"hud"]) return @"capsule.fill";
    if ([value containsString:@"popover"]) return @"rectangle.on.rectangle";
    if ([value containsString:@"spotlight"]) return @"magnifyingglass";
    if ([value containsString:@"picker"]) return @"list.bullet.rectangle";
    if ([value containsString:@"tool"]) return @"wrench.and.screwdriver.fill";
    if ([value containsString:@"photo"]) return @"photo.on.rectangle.angled";
    return @"shippingbox.fill";
}

@end

#pragma mark - Toast

void CKDemoShowToast(UIView *container, NSString *message) {
    if (!container || message.length == 0) {
        return;
    }
    static NSInteger const kCKDemoToastTag = 0x434B544F;
    for (UIView *view in container.subviews) {
        if (view.tag == kCKDemoToastTag) {
            [view removeFromSuperview];
        }
    }

    UIView *toast = [[UIView alloc] initWithFrame:CGRectZero];
    toast.tag = kCKDemoToastTag;
    toast.translatesAutoresizingMaskIntoConstraints = NO;
    toast.backgroundColor = [[UIColor colorWithWhite:0.08 alpha:1.0] colorWithAlphaComponent:0.92];
    toast.layer.cornerRadius = 12;
    toast.layer.cornerCurve = kCACornerCurveContinuous;
    toast.userInteractionEnabled = NO;

    UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.text = message;
    label.textColor = [UIColor whiteColor];
    label.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentCenter;
    [toast addSubview:label];
    [NSLayoutConstraint activateConstraints:@[
        [label.topAnchor constraintEqualToAnchor:toast.topAnchor constant:10],
        [label.bottomAnchor constraintEqualToAnchor:toast.bottomAnchor constant:-10],
        [label.leadingAnchor constraintEqualToAnchor:toast.leadingAnchor constant:16],
        [label.trailingAnchor constraintEqualToAnchor:toast.trailingAnchor constant:-16],
    ]];

    [container addSubview:toast];
    [NSLayoutConstraint activateConstraints:@[
        [toast.centerXAnchor constraintEqualToAnchor:container.centerXAnchor],
        [toast.bottomAnchor constraintEqualToAnchor:container.safeAreaLayoutGuide.bottomAnchor constant:-24],
        [toast.leadingAnchor constraintGreaterThanOrEqualToAnchor:container.leadingAnchor constant:24],
        [toast.trailingAnchor constraintLessThanOrEqualToAnchor:container.trailingAnchor constant:-24],
    ]];

    toast.alpha = 0;
    toast.transform = CGAffineTransformMakeTranslation(0, 8);
    [UIView animateWithDuration:0.2 animations:^{
        toast.alpha = 1;
        toast.transform = CGAffineTransformIdentity;
    }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [UIView animateWithDuration:0.25 animations:^{
            toast.alpha = 0;
        } completion:^(BOOL finished) {
            [toast removeFromSuperview];
        }];
    });
}