//
//  DemoViewController.m
//  AliyunOSSKitDemo
//
//  首页一级分类：展示 AliyunOSSKit 示例，点击进入分类页查看具体示例与代码。
//

#import "DemoViewController.h"
#import "CKDemoCatalog.h"
#import "CKDemoCategoryViewController.h"
#import "CKDemoCells.h"
#import "CKDemoTheme.h"

@interface DemoViewController ()
@property (nonatomic, strong) NSArray<CKDemoCategory *> *categories;
@property (nonatomic, strong) UILabel *footerLabel;
@end

@implementation DemoViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.title = @"AliyunOSSKit";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    self.navigationController.navigationBar.prefersLargeTitles = YES;

    self.view.backgroundColor = [CKDemoTheme pageBackgroundColor];
    self.tableView.backgroundColor = [CKDemoTheme pageBackgroundColor];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 90;
    self.tableView.separatorInset = UIEdgeInsetsMake(0, 76, 0, 16);
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.tableView.sectionHeaderTopPadding = 14;

    [self.tableView registerClass:[CKDemoCategoryCell class] forCellReuseIdentifier:@"CKDemoCategoryCell"];
    self.categories = [CKDemoCatalog categories];

    self.footerLabel = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 0, 44)];
    self.footerLabel.textAlignment = NSTextAlignmentCenter;
    self.footerLabel.font = [CKDemoTheme captionFont];
    self.footerLabel.textColor = [CKDemoTheme secondaryTextColor];
    self.footerLabel.text = @"选择分类，进入查看具体示例与代码";
    self.tableView.tableFooterView = self.footerLabel;

    [self setupHeroHeader];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.navigationController.navigationBar.prefersLargeTitles = YES;
}

#pragma mark - 顶部 Hero

- (void)setupHeroHeader {
    CGFloat width = MAX(CGRectGetWidth(self.tableView.bounds), CGRectGetWidth(self.view.bounds));
    CGFloat height = 132;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, height)];
    header.backgroundColor = [UIColor clearColor];
    header.autoresizingMask = UIViewAutoresizingFlexibleWidth;

    CKDemoGradientView *card = [[CKDemoGradientView alloc] initWithFrame:CGRectZero];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.colors = @[[UIColor systemPurpleColor], [UIColor systemIndigoColor]];
    card.layer.cornerRadius = 20;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.clipsToBounds = YES;
    [header addSubview:card];

    UIView *badge = [CKDemoTheme iconBadgeWithSymbolName:@"cloud.fill" color:[UIColor whiteColor] size:50];

    UILabel *titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    titleLabel.text = @"AliyunOSSKit 示例";
    titleLabel.textColor = [UIColor whiteColor];
    titleLabel.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];

    UILabel *subtitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    subtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    subtitleLabel.text = @"阿里云 OSS 上传组件 · 配置注入 / 上传 / 水印 / 外网地址回显";
    subtitleLabel.textColor = [[UIColor whiteColor] colorWithAlphaComponent:0.9];
    subtitleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    subtitleLabel.numberOfLines = 2;

    NSInteger totalItems = 0;
    for (CKDemoCategory *category in self.categories) {
        totalItems += category.itemCount;
    }

    UILabel *statsLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    statsLabel.translatesAutoresizingMaskIntoConstraints = NO;
    statsLabel.text = [NSString stringWithFormat:@"%lu 个大类  ·  %ld 个示例",
                       (unsigned long)self.categories.count, (long)totalItems];
    statsLabel.textColor = [[UIColor whiteColor] colorWithAlphaComponent:0.82];
    statsLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];

    UIStackView *textStack = [[UIStackView alloc] initWithArrangedSubviews:@[titleLabel, subtitleLabel, statsLabel]];
    textStack.axis = UILayoutConstraintAxisVertical;
    textStack.alignment = UIStackViewAlignmentLeading;
    textStack.spacing = 5;
    textStack.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:badge];
    [card addSubview:textStack];

    [NSLayoutConstraint activateConstraints:@[
        [card.topAnchor constraintEqualToAnchor:header.topAnchor constant:4],
        [card.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:CKDemoPageInset],
        [card.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-CKDemoPageInset],
        [card.bottomAnchor constraintEqualToAnchor:header.bottomAnchor constant:-12],

        [badge.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [badge.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],

        [textStack.leadingAnchor constraintEqualToAnchor:badge.trailingAnchor constant:14],
        [textStack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [textStack.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
    ]];

    self.tableView.tableHeaderView = header;
}

#pragma mark - Table view data source

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.categories.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    CKDemoCategoryCell *cell = [tableView dequeueReusableCellWithIdentifier:@"CKDemoCategoryCell" forIndexPath:indexPath];
    [cell configureWithCategory:self.categories[indexPath.row]];
    return cell;
}

#pragma mark - Table view delegate

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    CKDemoCategory *category = self.categories[indexPath.row];
    CKDemoCategoryViewController *controller = [[CKDemoCategoryViewController alloc] initWithCategory:category];
    [self.navigationController pushViewController:controller animated:YES];
}

@end