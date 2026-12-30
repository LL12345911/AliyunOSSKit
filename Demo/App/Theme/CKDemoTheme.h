//
//  CKDemoTheme.h
//  CarolKitDemo
//
//  Demo 公共视觉规范：语义色、字体、卡片容器、按钮、标签与轻提示。
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 页面左右边距与卡片圆角
FOUNDATION_EXPORT CGFloat const CKDemoPageInset;
FOUNDATION_EXPORT CGFloat const CKDemoCardCornerRadius;

/// 统一按钮样式
typedef NS_ENUM(NSInteger, CKDemoButtonStyle) {
    CKDemoButtonStylePrimary,    ///< 主色实心按钮
    CKDemoButtonStyleSuccess,    ///< 成功/上传主按钮
    CKDemoButtonStyleSecondary,  ///< 次要按钮（浅灰底）
    CKDemoButtonStyleQuiet,      ///< 无底色文字按钮
};

@interface CKDemoTheme : NSObject

/// 应用启动时调用一次：统一导航栏外观
+ (void)applyGlobalAppearance;

+ (UIColor *)pageBackgroundColor;
+ (UIColor *)cardBackgroundColor;
+ (UIColor *)tertiaryFillColor;
+ (UIColor *)accentColor;
+ (UIColor *)secondaryTextColor;
+ (UIFont *)titleFont;
+ (UIFont *)bodyFont;
+ (UIFont *)captionFont;
+ (UIFont *)monoFontOfSize:(CGFloat)size;

/// 卡片容器（圆角、连续圆角、细描边）
+ (UIView *)cardView;
/// 将内容包进卡片并统一设置内边距（默认 16pt）
+ (UIView *)cardWithContentView:(UIView *)contentView;
+ (UIView *)cardWithContentView:(UIView *)contentView insets:(UIEdgeInsets)insets;

/// 图标胶囊：浅色圆角底 + SF Symbol
+ (UIView *)iconBadgeWithSymbolName:(NSString *)symbolName
                              color:(UIColor *)color
                               size:(CGFloat)size;

/// 卡片小标题行：图标 + 标题 + 可选右侧控件
+ (UIStackView *)cardHeaderWithTitle:(NSString *)title
                          symbolName:(NSString *)symbolName
                        trailingView:(nullable UIView *)trailingView;

+ (UILabel *)sectionTitleLabelWithText:(NSString *)text;
+ (UILabel *)captionLabelWithText:(nullable NSString *)text;
+ (UILabel *)pillLabelWithText:(NSString *)text color:(UIColor *)color;

/// 统一按钮（使用 UIButtonConfiguration，自动适配深色模式与禁用态）
+ (UIButton *)buttonWithTitle:(NSString *)title
                   symbolName:(nullable NSString *)symbolName
                        style:(CKDemoButtonStyle)style;

/// 浅色底按钮：用于同级的筛选/选择操作
+ (UIButton *)softButtonWithTitle:(NSString *)title
                       symbolName:(nullable NSString *)symbolName
                        tintColor:(UIColor *)tintColor;

/// 统一输入框样式（圆角浅灰底、内边距、清除按钮）
+ (UITextField *)textFieldWithPlaceholder:(NSString *)placeholder;

/// 根据 subspec 返回分类色与对应 SF Symbol
+ (UIColor *)colorForSubspec:(NSString *)subspec;
+ (NSString *)symbolForSubspec:(NSString *)subspec;

/// 根据一级分类 key 返回分类色与图标
+ (UIColor *)colorForCategoryKey:(NSString *)categoryKey;
+ (NSString *)symbolForCategoryKey:(NSString *)categoryKey;

@end

/// 渐变色视图（首页 Hero 卡片使用）
@interface CKDemoGradientView : UIView

@property (nonatomic, copy) NSArray<UIColor *> *colors;

@end

/// 底部轻提示（复制成功、状态变化等），自动消失
FOUNDATION_EXPORT void CKDemoShowToast(UIView *container, NSString *message);

NS_ASSUME_NONNULL_END