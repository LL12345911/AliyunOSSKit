//
//  CKDemoCategoryViewController.m
//  AliyunOSSKitDemo
//

#import "CKDemoCategoryViewController.h"
#import "CKDemoDetailViewController.h"
#import "CKDemoCells.h"
#import "CKDemoTheme.h"

@interface CKDemoCategoryViewController () <UISearchResultsUpdating>
@property (nonatomic, strong) CKDemoCategory *category;
@property (nonatomic, strong) NSArray<CKDemoSection *> *sections;
@property (nonatomic, strong) NSArray<CKDemoSection *> *visibleSections;
@property (nonatomic, strong) UISearchController *searchController;
@property (nonatomic, strong) UIView *emptyView;
@property (nonatomic, strong) UILabel *footerLabel;
@end

@implementation CKDemoCategoryViewController

- (instancetype)initWithCategory:(CKDemoCategory *)category {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) {
        _category = category;
        self.title = category.title;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.backgroundColor = [CKDemoTheme pageBackgroundColor];
    self.tableView.backgroundColor = [CKDemoTheme pageBackgroundColor];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 76;
    self.tableView.separatorInset = UIEdgeInsetsMake(0, 68, 0, 16);
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.tableView.sectionHeaderTopPadding = 14;

    [self.tableView registerClass:[CKDemoItemCell class] forCellReuseIdentifier:@"CKDemoItemCell"];
    self.sections = self.category.sections;
    self.visibleSections = self.sections;

    self.footerLabel = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 0, 44)];
    self.footerLabel.textAlignment = NSTextAlignmentCenter;
    self.footerLabel.font = [CKDemoTheme captionFont];
    self.footerLabel.textColor = [CKDemoTheme secondaryTextColor];
    self.tableView.tableFooterView = self.footerLabel;

    self.searchController = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.searchController.searchResultsUpdater = self;
    self.searchController.obscuresBackgroundDuringPresentation = NO;
    self.searchController.searchBar.placeholder = @"搜索本分类下的示例";
    self.navigationItem.searchController = self.searchController;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.definesPresentationContext = YES;

    [self setupHeaderView];
    [self setupEmptyView];
    [self updateVisibleSections];
    [self refreshEmptyState];
}

#pragma mark - 顶部分类信息

- (void)setupHeaderView {
    CGFloat width = MAX(CGRectGetWidth(self.tableView.bounds), CGRectGetWidth(self.view.bounds));
    CGFloat height = 134;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, height)];
    header.backgroundColor = [UIColor clearColor];
    header.autoresizingMask = UIViewAutoresizingFlexibleWidth;

    UIColor *color = [CKDemoTheme colorForCategoryKey:self.category.key];
    UIView *badge = [CKDemoTheme iconBadgeWithSymbolName:[CKDemoTheme symbolForCategoryKey:self.category.key]
                                                   color:color
                                                    size:48];

    UILabel *titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    titleLabel.text = self.category.title;
    titleLabel.font = [UIFont systemFontOfSize:18 weight:UIFontWeightBold];
    titleLabel.textColor = [UIColor labelColor];
    titleLabel.numberOfLines = 1;

    UILabel *subtitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    subtitleLabel.text = self.category.subtitle;
    subtitleLabel.font = [CKDemoTheme captionFont];
    subtitleLabel.textColor = [CKDemoTheme secondaryTextColor];
    subtitleLabel.numberOfLines = 2;

    UILabel *metaLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    metaLabel.text = [NSString stringWithFormat:@"%ld 个分组  ·  %ld 个示例",
                      (long)self.category.sectionCount, (long)self.category.itemCount];
    metaLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    metaLabel.textColor = color;

    UIStackView *textStack = [[UIStackView alloc] initWithArrangedSubviews:@[titleLabel, subtitleLabel, metaLabel]];
    textStack.axis = UILayoutConstraintAxisVertical;
    textStack.alignment = UIStackViewAlignmentFill;
    textStack.spacing = 4;

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[badge, textStack]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentTop;
    row.spacing = 14;

    UIView *card = [CKDemoTheme cardWithContentView:row];
    [header addSubview:card];
    [NSLayoutConstraint activateConstraints:@[
        [card.topAnchor constraintEqualToAnchor:header.topAnchor constant:4],
        [card.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:CKDemoPageInset],
        [card.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-CKDemoPageInset],
        [card.bottomAnchor constraintEqualToAnchor:header.bottomAnchor constant:-12],
    ]];
    self.tableView.tableHeaderView = header;
}

#pragma mark - 空状态

- (void)setupEmptyView {
    UIView *empty = [[UIView alloc] initWithFrame:CGRectZero];
    empty.backgroundColor = [UIColor clearColor];

    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"magnifyingglass"]];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.tintColor = [UIColor tertiaryLabelColor];
    icon.preferredSymbolConfiguration =
        [UIImageSymbolConfiguration configurationWithPointSize:30 weight:UIImageSymbolWeightRegular];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectZero];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.text = @"没有找到匹配的示例";
    title.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    title.textColor = [UIColor secondaryLabelColor];

    UILabel *subtitle = [[UILabel alloc] initWithFrame:CGRectZero];
    subtitle.translatesAutoresizingMaskIntoConstraints = NO;
    subtitle.text = @"换个关键词试试，或清空搜索查看本分类全部示例";
    subtitle.font = [CKDemoTheme captionFont];
    subtitle.textColor = [UIColor tertiaryLabelColor];
    subtitle.textAlignment = NSTextAlignmentCenter;
    subtitle.numberOfLines = 0;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[icon, title, subtitle]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 10;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [empty addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [stack.centerXAnchor constraintEqualToAnchor:empty.centerXAnchor],
        [stack.centerYAnchor constraintEqualToAnchor:empty.centerYAnchor constant:-50],
        [stack.leadingAnchor constraintGreaterThanOrEqualToAnchor:empty.leadingAnchor constant:32],
        [stack.trailingAnchor constraintLessThanOrEqualToAnchor:empty.trailingAnchor constant:-32],
    ]];
    self.emptyView = empty;
}

- (void)refreshEmptyState {
    NSInteger count = [self totalItemCount];
    self.tableView.backgroundView = count == 0 ? self.emptyView : nil;
}

- (NSInteger)totalItemCount {
    NSInteger count = 0;
    for (CKDemoSection *section in self.visibleSections) {
        count += (NSInteger)section.items.count;
    }
    return count;
}

- (void)updateVisibleSections {
    NSString *keyword = [self.searchController.searchBar.text
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

    if (keyword.length == 0) {
        self.visibleSections = self.sections;
    } else {
        NSMutableArray<CKDemoSection *> *filtered = [NSMutableArray array];
        for (CKDemoSection *section in self.sections) {
            NSArray<CKDemoItem *> *matched = [section.items filteredArrayUsingPredicate:
                [NSPredicate predicateWithBlock:^BOOL(CKDemoItem *item, NSDictionary<NSString *, id> *bindings) {
                    return [item.title localizedCaseInsensitiveContainsString:keyword] ||
                           [item.summary localizedCaseInsensitiveContainsString:keyword] ||
                           [item.subspec localizedCaseInsensitiveContainsString:keyword];
                }]];
            if (matched.count > 0) {
                [filtered addObject:[CKDemoSection sectionWithTitle:section.title items:matched]];
            }
        }
        self.visibleSections = filtered;
    }

    NSInteger count = [self totalItemCount];
    if (keyword.length > 0) {
        self.footerLabel.text = [NSString stringWithFormat:@"找到 %ld 个示例", (long)count];
    } else {
        self.footerLabel.text = [NSString stringWithFormat:@"共 %ld 个分组 · %ld 个示例 · 点击查看详情与代码",
                                 (long)self.sections.count, (long)count];
    }
    [self.tableView reloadData];
    [self refreshEmptyState];
}

#pragma mark - 搜索

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    [self updateVisibleSections];
}

#pragma mark - Table view data source

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.visibleSections.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.visibleSections[section].items.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    CKDemoSection *s = self.visibleSections[section];
    return [NSString stringWithFormat:@"%@  ·  %lu", s.title, (unsigned long)s.items.count];
}

- (void)tableView:(UITableView *)tableView willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section {
    if ([view isKindOfClass:[UITableViewHeaderFooterView class]]) {
        UITableViewHeaderFooterView *header = (UITableViewHeaderFooterView *)view;
        header.textLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        header.textLabel.textColor = [CKDemoTheme secondaryTextColor];
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    CKDemoItemCell *cell = [tableView dequeueReusableCellWithIdentifier:@"CKDemoItemCell" forIndexPath:indexPath];
    CKDemoItem *item = self.visibleSections[indexPath.section].items[indexPath.row];
    [cell configureWithItem:item];
    return cell;
}

#pragma mark - Table view delegate

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    CKDemoItem *item = self.visibleSections[indexPath.section].items[indexPath.row];
    CKDemoDetailViewController *detail = [[CKDemoDetailViewController alloc] initWithItem:item];
    [self.navigationController pushViewController:detail animated:YES];
}

@end