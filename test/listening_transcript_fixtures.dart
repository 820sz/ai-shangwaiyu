/// v2.40 录音稿测试夹具（离线 HTML/Markdown fixture，不联网）。
///
/// 2026-12-16 实测的 NPR 页面形状（BRIEF §0 + 本机 curl）：
/// - 单集页有文稿：`<body class="… has-transcript has-no-branding …">` +
///   `<a class="audio-tool audio-tool-transcript" href="https://www.npr.org/transcripts/nx-s1-6075931">`；
///   页脚永远有 `<a href="/transcripts/">Transcripts</a>`（索引页，不能当本集文稿）；
/// - 旧重播集（Nov 27 counterfeit rerun）：`body class="… no-transcript …"`，无文稿链接；
/// - 文稿页：`<h1 class="transcript">` + `<div class="transcript storytext">`，
///   说话人是 `NAME, ROLE:` 或单字 `SEGARRA:`（可独占一段、也可与正文同段），
///   无时间戳；夹 `(SOUNDBITE OF MUSIC)`、`Sponsor Message`、订阅/页脚噪声。
library;

import 'package:readflow/services/listening/listening_catalog.dart';

/// 2026-12-14 Life Kit（有公开文稿；storyId 是 `nx-s1-6075931`，非纯数字）。
const String kTranscriptStoryUrl =
    'https://www.npr.org/transcripts/nx-s1-6075931';
const String kTranscriptEpisodeUrl =
    'https://www.npr.org/2026/12/14/nx-s1-6075931/'
    'how-women-can-get-a-better-deal-at-home-and-at-work';

/// 2026-11-27 Life Kit counterfeit rerun（本集 `no-transcript`；原集 2024-10-22 有文稿）。
const String kNov27EpisodeUrl =
    'https://www.npr.org/2026/11/27/nx-s1-6051074/'
    'how-to-avoid-counterfeit-and-unsafe-products-online';
const String kNov27OriginalTranscriptUrl =
    'https://www.npr.org/transcripts/1211483966';

ListeningEpisode transcriptEpisode({
  String id = 'ep-tr-1',
  String link = kTranscriptEpisodeUrl,
  String title = 'How to sleep better',
}) =>
    ListeningEpisode(
      id: id,
      sourceId: 'npr_life_kit',
      title: title,
      audioUrl: 'https://cdn.example.com/$id.mp3',
      link: link,
    );

/// 截图那集：Nov 27 rerun（本集没公开文稿，原集有）。
ListeningEpisode nov27Episode({String id = 'ep-tr-nov27'}) => ListeningEpisode(
      id: id,
      sourceId: 'npr_life_kit',
      title: 'How to avoid counterfeit and unsafe products online',
      audioUrl: 'https://cdn.example.com/$id.mp3',
      link: kNov27EpisodeUrl,
    );

const String _nprFooter = '<footer><ul class="npr-footer">'
    '<li><a href="/transcripts/">Transcripts</a></li>'
    '<li><a href="/about">About</a></li></ul></footer>';

/// 单集页：真实 NPR 形态（有文稿时 body 带 `has-transcript` + 文稿链接）。
String episodeHtml({required bool withTranscript}) => '''
<!DOCTYPE html><html><head><title>How to sleep better : Life Kit : NPR</title></head>
<body class="news tmplShowEpisode story-layout is-buildout ${withTranscript ? 'has-transcript' : 'no-transcript'} has-no-branding has-podcast-tools">
<nav><a href="/">NPR</a><a href="/news">News</a></nav>
<h1>How to sleep better</h1>
<p>We all know we should sleep more. But how do you actually do it?</p>
${withTranscript ? '<a class="audio-tool audio-tool-transcript" href="$kTranscriptStoryUrl">Transcript</a>' : '<p>This episode originally aired in 2024.</p>'}
$_nprFooter
</body></html>
''';

/// 截图那集（Nov 27 rerun）：`no-transcript`、没有 /transcripts/<id> 链接，页脚仍有索引链接。
String nov27EpisodeHtml() => '''
<!DOCTYPE html><html><head><title>How to avoid counterfeit and unsafe products online : Life Kit : NPR</title></head>
<body class="news tmplShowEpisode story-layout is-buildout no-transcript has-no-branding has-podcast-tools idnx-s1-6051074">
<nav><a href="/">NPR</a><a href="/news">News</a></nav>
<h1>How to avoid counterfeit and unsafe products online</h1>
<p>This episode originally aired on October 22, 2024.</p>
$_nprFooter
</body></html>
''';

/// 2026-12-14 NPR 文稿页（head 里 h1.transcript，正文 div.transcript.storytext）。
String transcriptHtml() => '''
<!DOCTYPE html><html><head><title>How to sleep better : Life Kit : NPR</title></head>
<body>
<header><nav><a href="/">NPR</a><a href="/news">News</a></nav></header>
<h1 class="transcript">How to sleep better</h1>
<div class="transcript storytext" aria-label="Transcript">
<div class="transcript__heading">Transcript</div>
<p>MARIELLE SEGARRA, HOST: </p>
<p>Today we are talking about sleep, and why it is so hard to get a good night of rest. Our guest says the answer is simpler than you think, and it starts in the morning.</p>
<p>STEVEN LOCKLEY, SLEEP SCIENTIST: Thanks for having me. The first thing to understand is that sleep is not a switch you flip at bedtime. It is a rhythm that your body prepares for all day long, and small habits can make a real difference.</p>
<p>(SOUNDBITE OF MUSIC)</p>
<p>SEGARRA: So what should people do in the morning if they want to sleep better at night?</p>
<p>LOCKLEY: Get light early. Walk outside within an hour of waking up, because daylight tells your brain that the day has started. It also helps you fall asleep faster later on, and it keeps your internal clock steady.</p>
<p>Sponsor Message</p>
<p>Support for NPR comes from our sponsors. Subscribe to our newsletter for more stories like this.</p>
<p>SEGARRA: And what about naps? A lot of listeners ask us whether a short nap is helpful or harmful.</p>
<p>LOCKLEY: A short nap can be useful if it stays under twenty minutes. If you sleep longer than that, you may wake up groggy and ruin the rest of your day. Keep it early and keep it brief, and set an alarm so you do not drift into deep sleep.</p>
<p>SEGARRA: What about the weekend? Can we catch up on lost sleep on Saturday morning?</p>
<p>LOCKLEY: You can recover a little, but you cannot fully repay the debt. A fixed wake-up time is the most powerful tool we have. Stick to it even on weekends, and your body will thank you.</p>
<p>SEGARRA: Thank you so much for joining us today.</p>
<p>LOCKLEY: Thank you for having me.</p>
</div>
<footer><p>Copyright 2026 NPR. All rights reserved.</p><p>Read more at npr.org</p></footer>
</body></html>
''';

/// 官方 fetch 返回的 Markdown（NPR 文稿页经服务端抓取后的形态）。
String transcriptMarkdown() => '''
# How to sleep better

[Skip to main content](https://www.npr.org/skip)

## Transcript

**MARIELLE SEGARRA, HOST:**

Today we are talking about sleep, and why it is so hard to get a good night of rest. Our guest says the answer is simpler than you think, and it starts in the morning.

**STEVEN LOCKLEY, SLEEP SCIENTIST:**

Thanks for having me. The first thing to understand is that sleep is not a switch you flip at bedtime. It is a rhythm that your body prepares for all day long, and small habits can make a real difference.

**SEGARRA:**

So what should people do in the morning if they want to sleep better at night?

**LOCKLEY:**

Get light early. Walk outside within an hour of waking up, because daylight tells your brain that the day has started. It also helps you fall asleep faster later on, and it keeps your internal clock steady.

Sponsor Message

Support for NPR comes from our sponsors.

**SEGARRA:**

And what about naps? A lot of listeners ask us whether a short nap is helpful or harmful.

**LOCKLEY:**

A short nap can be useful if it stays under twenty minutes. If you sleep longer than that, you may wake up groggy and ruin the rest of your day. Keep it early and keep it brief, and set an alarm so you do not drift into deep sleep.

**SEGARRA:**

What about the weekend? Can we catch up on lost sleep on Saturday morning?

**LOCKLEY:**

You can recover a little, but you cannot fully repay the debt. A fixed wake-up time is the most powerful tool we have. Stick to it even on weekends, and your body will thank you.

**SEGARRA:**

Thank you so much for joining us today.

**LOCKLEY:**

Thank you for having me.
''';
