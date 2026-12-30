//
//  CKDemoCells.m
//  AliyunOSSKitDemo
//

#import "CKDemoCells.h"
#import "CKDemoTheme.h"

#pragma mark - 一级分类 Cell

@interface CKDemoCategoryCell ()
@property (nonatomic, strong) UIView *iconBackgroundView;
@property (nonatomic, strong) UIImageView *iconImageView;
@property (nonatomic, strong) UILabel *categoryTitleLabel;
@property (nonatomic, strong) UILabel *categorySubtitleLabel;
@property (nonatomic, strong) UILabel *countLabel;
@end

@implementation CKDemoCategoryCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        self.selectionStyle = UITableViewCellSelectionStyleDefault;
        self.backgroundColor = [CKDemoTheme cardBackgroundColor];

        _iconBackgroundView = [[UIView alloc] initWithFrame:CGRectZero];
        _iconBackgroundView.translatesAutoresizingMaskIntoConstraints = NO;
        _iconBackgroundView.layer.cornerRadius = 13;
        _iconBackgroundView.layer.cornerCurve = kCACornerCurveContinuous;
        [_iconBackgroundView.widthAnchor constraintEqualToConstant:46].active = YES;
        [_iconBackgroundView.heightAnchor constraintEqualToConstant:46].active = YES;
        [self.contentView addSubview:_iconBackgroundView];

        _iconImageView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _iconImageView.translatesAutoresizingMaskIntoConstraints = NO;
        _iconImageView.contentMode = UIViewContentModeScaleAspectFit;
        _iconImageView.preferredSymbolConfiguration =
            [UIImageSymbolConfiguration configurationWithPointSize:21 weight:UIImageSymbolWeightSemibold];
        [_iconBackgroundView addSubview:_iconImageView];
        [NSLayoutConstraint activateConstraints:@[
            [_iconImageView.centerXAnchor constraintEqualToAnchor:_iconBackgroundView.centerXAnchor],
            [_iconImageView.centerYAnchor constraintEqualToAnchor:_iconBackgroundView.centerYAnchor],
        ]];

        _categoryTitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _categoryTitleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
        _categoryTitleLabel.textColor = [UIColor labelColor];
        _categoryTitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;

        _countLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _countLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _countLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
        _countLabel.textAlignment = NSTextAlignmentCenter;
        _countLabel.layer.cornerRadius = 11;
        _countLabel.clipsToBounds = YES;
        [_countLabel.heightAnchor constraintEqualToConstant:22].active = YES;
        [_countLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [_countLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

        UIStackView *titleRow = [[UIStackView alloc] initWithArrangedSubviews:@[_categoryTitleLabel, _countLabel]];
        titleRow.axis = UILayoutConstraintAxisHorizontal;
        titleRow.alignment = UIStackViewAlignmentCenter;
        titleRow.spacing = 8;

        _categorySubtitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _categorySubtitleLabel.font = [UIFont systemFontOfSize:12];
        _categorySubtitleLabel.textColor = [CKDemoTheme secondaryTextColor];
        _categorySubtitleLabel.numberOfLines = 2;
        _categorySubtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;

        UIStackView *textStack = [[UIStackView alloc] initWithArrangedSubviews:@[titleRow, _categorySubtitleLabel]];
        textStack.axis = UILayoutConstraintAxisVertical;
        textStack.alignment = UIStackViewAlignmentFill;
        textStack.spacing = 5;
        textStack.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:textStack];

        [NSLayoutConstraint activateConstraints:@[
            [_iconBackgroundView.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
            [_iconBackgroundView.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
            [_iconBackgroundView.topAnchor constraintGreaterThanOrEqualToAnchor:self.contentView.topAnchor constant:14],

            [textStack.leadingAnchor constraintEqualToAnchor:_iconBackgroundView.trailingAnchor constant:14],
            [textStack.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-8],
            [textStack.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:14],
            [textStack.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-14],
            [self.contentView.heightAnchor constraintGreaterThanOrEqualToConstant:86],
        ]];
    }
    return self;
}

- (void)configureWithCategory:(CKDemoCategory *)category {
    UIColor *color = [CKDemoTheme colorForCategoryKey:category.key];
    self.iconBackgroundView.backgroundColor = [color colorWithAlphaComponent:0.16];
    self.iconImageView.tintColor = color;
    self.iconImageView.image = [UIImage systemImageNamed:[CKDemoTheme symbolForCategoryKey:category.key]];

    self.categoryTitleLabel.text = category.title;
    self.categorySubtitleLabel.text = category.subtitle;
    self.countLabel.text = [NSString stringWithFormat:@" %ld 个示例 ", (long)category.itemCount];
    self.countLabel.textColor = color;
    self.countLabel.backgroundColor = [color colorWithAlphaComponent:0.14];
}

@end

#pragma mark - 示例条目 Cell

@interface CKDemoItemCell ()
@property (nonatomic, strong) UIView *iconBackgroundView;
@property (nonatomic, strong) UIImageView *iconImageView;
@property (nonatomic, strong) UILabel *demoTitleLabel;
@property (nonatomic, strong) UILabel *demoSummaryLabel;
@property (nonatomic, strong) UILabel *tagLabel;
@end

@implementation CKDemoItemCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        self.selectionStyle = UITableViewCellSelectionStyleDefault;
        self.backgroundColor = [CKDemoTheme cardBackgroundColor];

        _iconBackgroundView = [[UIView alloc] initWithFrame:CGRectZero];
        _iconBackgroundView.translatesAutoresizingMaskIntoConstraints = NO;
        _iconBackgroundView.layer.cornerRadius = 11;
        _iconBackgroundView.layer.cornerCurve = kCACornerCurveContinuous;
        [_iconBackgroundView.widthAnchor constraintEqualToConstant:40].active = YES;
        [_iconBackgroundView.heightAnchor constraintEqualToConstant:40].active = YES;
        [self.contentView addSubview:_iconBackgroundView];

        _iconImageView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _iconImageView.translatesAutoresizingMaskIntoConstraints = NO;
        _iconImageView.contentMode = UIViewContentModeScaleAspectFit;
        _iconImageView.preferredSymbolConfiguration =
            [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightSemibold];
        [_iconBackgroundView addSubview:_iconImageView];
        [NSLayoutConstraint activateConstraints:@[
            [_iconImageView.centerXAnchor constraintEqualToAnchor:_iconBackgroundView.centerXAnchor],
            [_iconImageView.centerYAnchor constraintEqualToAnchor:_iconBackgroundView.centerYAnchor],
        ]];

        _demoTitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _demoTitleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        _demoTitleLabel.textColor = [UIColor labelColor];
        _demoTitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [_demoTitleLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh
                                                         forAxis:UILayoutConstraintAxisHorizontal];

        _tagLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _tagLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _tagLabel.font = [UIFont systemFontOfSize:10.5 weight:UIFontWeightSemibold];
        _tagLabel.textAlignment = NSTextAlignmentCenter;
        _tagLabel.layer.cornerRadius = 10;
        _tagLabel.clipsToBounds = YES;
        [_tagLabel.heightAnchor constraintEqualToConstant:20].active = YES;
        [_tagLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [_tagLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

        UIStackView *titleRow = [[UIStackView alloc] initWithArrangedSubviews:@[_demoTitleLabel, _tagLabel]];
        titleRow.axis = UILayoutConstraintAxisHorizontal;
        titleRow.alignment = UIStackViewAlignmentCenter;
        titleRow.spacing = 8;

        _demoSummaryLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _demoSummaryLabel.font = [UIFont systemFontOfSize:12];
        _demoSummaryLabel.textColor = [CKDemoTheme secondaryTextColor];
        _demoSummaryLabel.numberOfLines = 2;
        _demoSummaryLabel.lineBreakMode = NSLineBreakByTruncatingTail;

        UIStackView *textStack = [[UIStackView alloc] initWithArrangedSubviews:@[titleRow, _demoSummaryLabel]];
        textStack.axis = UILayoutConstraintAxisVertical;
        textStack.alignment = UIStackViewAlignmentFill;
        textStack.spacing = 4;
        textStack.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:textStack];

        [NSLayoutConstraint activateConstraints:@[
            [_iconBackgroundView.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
            [_iconBackgroundView.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],

            [textStack.leadingAnchor constraintEqualToAnchor:_iconBackgroundView.trailingAnchor constant:12],
            [textStack.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-8],
            [textStack.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:12],
            [textStack.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-12],
            [self.contentView.heightAnchor constraintGreaterThanOrEqualToConstant:72],
        ]];
    }
    return self;
}

- (void)configureWithItem:(CKDemoItem *)item {
    UIColor *color = [CKDemoTheme colorForSubspec:item.subspec];
    self.iconBackgroundView.backgroundColor = [color colorWithAlphaComponent:0.16];
    self.iconImageView.tintColor = color;
    self.iconImageView.image = [UIImage systemImageNamed:[CKDemoTheme symbolForSubspec:item.subspec]];

    self.demoTitleLabel.text = item.title;
    self.demoSummaryLabel.text = item.summary;

    self.tagLabel.text = [NSString stringWithFormat:@" %@ ", item.subspec];
    self.tagLabel.textColor = color;
    self.tagLabel.backgroundColor = [color colorWithAlphaComponent:0.14];
}

@end