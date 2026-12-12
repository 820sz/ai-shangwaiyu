/// ReadFlow 统一设计系统「Rf」· 唯一入口。
///
/// 页面只 import 这一个文件：
/// ```dart
/// import '../../widgets/rf/rf.dart';
/// ```
///
/// 组成：
/// - [RfPage] / [RfPageHeader] / [RfBottomBar]：页面骨架与页头（全 App 同款）
/// - [RfCard] / [RfHeroCard] / [RfSectionTitle] / [RfListRow] / [RfMetricRow] /
///   [RfGridTile] / [RfTag]：卡片、列表行、区块标题
/// - [RfPrimaryButton] / [RfSecondaryButton] / [RfTertiaryButton] /
///   [RfHeaderAction] / [RfPillButton]：按钮三层 + 页头动作
/// - [showRfSheet] / [showRfConfirm] / [RfEmptyState] / [RfLoading] /
///   [RfErrorState] / [RfNotice]：弹层与状态
/// - [RfType] / [RfGap] / [RfRadius] / [RfGlass] / [RfBackdrop] / [RfTapScale]：令牌
///
/// 旧组件（`AppCard`/`V4JellyAppBar`/`BriefDateHead`/`PaperScaffold`…）保留名字
/// 但内部委托到本库，所以老页面不改也会跟着统一；新代码直接用 Rf 名字。
library;

export 'rf_buttons.dart';
export 'rf_cards.dart';
export 'rf_overlays.dart';
export 'rf_page.dart';
export 'rf_tokens.dart';
