/// 大肥鱼主题的用户可见短句（v2.43）。
///
/// 为什么单独放一处：主题里的「软萌口吻」只出现在少数角色时刻，功能说明、
/// 计费、错误提示一律不换。集中在这里便于 agent 核对边界，也方便用户一次改文案。
/// 原则：冷脸软萌、低打扰、不卖惨、不催 Token、不写「主人/宝宝/妈妈」。
library;

class BigFishCopy {
  BigFishCopy._();

  /// 退出弹层标题（替换原「辛苦啦，再学一会儿?」）
  static const String exitTitle = '辛苦啦用户~';

  /// 退出按钮（替换原「累了~休息啦」）
  static const String exitLeave = '本鱼先睡啦~';

  /// 材料中心「找材料」卡上沿的监工鱼气泡
  /// 主动分成两行，避免在 390dp 上把最后一个「哦」甩成孤字。
  static const String materialCenterBubble = '监工鱼在线营业中~\n认真看书哦';

  /// 阅读器文末（读完时）
  static const String readerEnd = '读到这儿啦，本鱼也合上书~';

  /// 输入首页无在读材料时的 Hero 副标
  static const String inputEmptyMeta = '挑一篇开始读,本鱼帮你记进度~';

  /// 助理对话 intro 卡标题
  static const String tutorIntro = '本鱼知道你现在的全部学习数据~';

  /// 追问抽屉空态
  static const String followUpEmpty = '想问什么就问，本鱼陪你一起看~';
}
