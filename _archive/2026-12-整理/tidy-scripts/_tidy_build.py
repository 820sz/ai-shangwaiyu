# -*- coding: utf-8 -*-
"""tidy §5 执行器：按 _tidy_mapping.py 把 docs 重排为「时间区/前端|后端|工程/功能域」，
加历史横幅、生成域索引/时间区 README/横向索引/docs README，修正引用，归档根目录散件。
只移动不删除（根目录散件移到 _archive/）。
"""
import os
import re
import subprocess
import sys
from datetime import datetime

ROOT = r"D:\readflow"
DOCS = os.path.join(ROOT, "docs")
ARCH = os.path.join(ROOT, "_archive", "2026-12-整理")

sys.path.insert(0, os.path.join(ROOT, "tool"))
from _tidy_mapping import BUCKETS, DOMAINS, MAP  # noqa: E402


def sh(*args, cwd=ROOT):
    return subprocess.run(args, cwd=cwd, capture_output=True, text=True, encoding="utf-8")


def read(p):
    with open(p, encoding="utf-8") as f:
        return f.read()


def write(p, s):
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w", encoding="utf-8", newline="\n") as f:
        f.write(s)


def first_para(text):
    lines = text.splitlines()
    for ln in lines:
        t = ln.strip()
        if not t or t.startswith(("#", ">", "|", "```", "---", "!", "[![")):
            continue
        if re.fullmatch(r"[-*_\s]{3,}", t):
            continue
        t = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", t)  # markdown 链接保留文字
        t = re.sub(r"[*`\[\]]", "", t).strip()
        if not t or t.startswith("---"):
            continue
        return t[:60] + ("…" if len(t) > 60 else "")
    return "（无摘要）"


def status_of(name, text):
    n = name.lower()
    if n.startswith("release-notes"):
        return "历史记录（已发布）"
    if n.startswith("delivery"):
        return "历史记录（交付索引）"
    if n.startswith(("qa", "audit", "p2-audit", "acceptance", "code-review")):
        return "历史记录（复核/验收）"
    if n.startswith("research/") or "/research" in n:
        return "历史记录（侦察）"
    if "implement" in n:
        return "现行（交付对照表）"
    if n.startswith(("handoff", "handover", "prompt-next")):
        return "历史记录（交接快照）"
    if n.startswith(("task-board", "plan-", "round", "v4-task-board", "v4-progress")):
        return "历史记录（当时的计划）"
    if n.startswith(("fight",)):
        return "历史记录"
    if "redesign" in n or "options" in n or "arch" in n or "status" in n:
        return "设计/方案（已落地部分见现行实现）"
    if n.startswith("spec-"):
        return "历史记录（设计规格）"
    return "历史记录"


BANNER = (
    "\n> ⚠️ **历史文档 · 不覆盖现行工作原则 · 不要照着执行。**\n"
    "> 现行入口：`docs/README.md` → `docs/横向索引-按功能域看各版本痕迹.md`；本文件只是当时的决策/进度记录。\n"
)

BANNER_NAMES = re.compile(
    r"^(TASK-BOARD|HANDOFF|HANDOVER|PROMPT-NEXT-SESSION|PLAN-2\.0|PLAN-V3|"
    r"ROUND\d-PLAN|IMPLEMENT-PLAN|V4-TASK-BOARD|V4-PROGRESS|NEXT-ROUND-BACKLOG)"
)


def add_banner(path, name):
    if not BANNER_NAMES.match(name):
        return False
    text = read(path)
    if "历史文档 · 不覆盖现行工作原则" in text:
        return False
    lines = text.splitlines()
    if lines and lines[0].startswith("#"):
        new = lines[0] + "\n" + BANNER + "\n".join(lines[1:])
    else:
        new = BANNER + text
    write(path, new)
    return True


def build_tree():
    moved = {}   # old rel (docs/...) -> new rel
    banner_hits = []
    for bucket, domains in MAP.items():
        for dkey, files in domains.items():
            rel = DOMAINS[dkey]
            dest_dir = os.path.join(DOCS, bucket, *rel.split("/"))
            os.makedirs(dest_dir, exist_ok=True)
            for f in files:
                src = os.path.join(DOCS, *f.split("/"))
                if not os.path.isfile(src):
                    print("MISSING:", f)
                    continue
                name = os.path.basename(f)
                dest = os.path.join(dest_dir, name)
                r = sh("git", "mv", src, dest)
                if r.returncode != 0:
                    print("git mv failed:", f, r.stderr[:200])
                    continue
                moved["docs/" + f.replace("\\", "/")] = (
                    "docs/" + "/".join([bucket, *rel.split("/"), name])
                )
                if add_banner(dest, name):
                    banner_hits.append(name)
    return moved, banner_hits


def load_principles():
    return {
        "in_capture": [
            "识图出问题先摊开真实提示词 + 给分析，再动代码（2026-09-28 用户明确）。",
            "精简、高级、实用第一，再谈丰富/趣味（2026-10-23 用户原话）。",
            "等待过程用可解释的形态（流式/骨架/进度），不要无意义转圈。",
        ],
        "reader": [
            "底部 UI 不许拥挤：一排按钮挤在一起是 2026-11-06 真机否掉的。",
            "字体/色调要高级，不能\"非常差\"；必须有真实阅读进度 %。",
            "先给几个方案让用户选，不要蒙头开盲盒（2026-11-04）。",
            "零常驻按钮 + 上滑控制台；进度可回顶/回底。",
        ],
        "mat_center": [
            "首页只给大功能分区，点进去再给子分区（2026-11-04 用户原话）。",
            "功能角色要理清：我的需求 / 今日精读 / 今日推荐 不许混。",
            "书架双形态：3D 轮播（看得到书侧标题）+ 详细书架（看得到书封）。",
            "封面尽量配材料自身的图/书封，不要满屏色块。",
        ],
        "mat_find": [
            "合为一个「找材料」：①自由搜 ②按我的情况找，各自独立搜索+结果页。",
            "搜中文书名/译名要想到原版英文名再搜（《原子习惯》→ Atomic Habits）。",
            "原版搜不到 → 搜这本书的二手解析/书评/读后感；**不准拿沾边关键词凑数**。",
            "准确性优先；AI 改写必须明确标注非原文。",
        ],
        "out_practice": [
            "四阶并行：写词/写句/写段/写篇，从哪阶开始都行。",
            "练习材料必须标来源/年份/套数；四六级分桶，不许混排。",
            "批改按 rubric 给维度分 + 折算档位，不评假分。",
        ],
        "assist": [
            "助理/我的要与输入板块同水准，不许\"表面做、点进去又一坨屎\"。",
            "五维现状：先给能核对的数字，再给依据和下一步动作。",
            "任务可编辑、复盘有数字；\"开始\"不许直接标记完成。",
        ],
        "mine": [
            "我的页要高级精美；名片背景不能被糊掉。",
            "关于三件套（声明/特色/思想）；思想按用户原文，不改写不\"学术合理化\"。",
        ],
        "visual": [
            "高级、精美、不喧宾夺主、有逼格；技术为内容服务（2026-11-03 用户要求）。",
            "不要只在大界面表面做，点进每个功能都要同水准（2026-11-03）。",
            "换视觉必须真改结构，不是换皮；页面级验收只用真实屏幕渲染（2026-11-04 教训）。",
        ],
        "release": [
            "更新说明是\"给我汇报工作的提示词\"，不是规规矩矩的升级条目（2026-11-01 原话）。",
            "一次完整交付，不单独打修复包（2026-11-06 拍板）。",
            "用户走应用内「检查更新」验收；APK 桌面留一份便于重装。",
        ],
        "qa": [
            "不许\"预览好看、实际缺斤少两/bug 一堆\"（2026-11-06 用户强调）。",
            "每项要有 file:line + 真实渲染 read_image + 定向测试 三重证据。",
            "测试全绿不算效果，以真机/内置更新验收为准。",
        ],
        "plan": [
            "先分析根因再改；不清楚先问，不许闭门造车（2026-09-28 用户点名）。",
            "只做用户点名的事，不擅自加功能；每批做完就报一次。",
            "先出方案 + 真实渲染给用户选，再实现；不许\"先跑起来再说\"。",
        ],
        "product": [
            "精简、高级、实用第一，再增加前端丰富性与趣味性（2026-10-23 原话）。",
            "整个前端都要升级，不只 UI：交互、分类逻辑都要（同上）。",
            "从\"工具集\"变成\"会指导你的学习系统\"（2.0 定位）。",
        ],
        "spec": [
            "发布说明书写法：像汇报工作，不像更新日志条目（2026-11-01）。",
            "同一事实只留一个出处，其它文档指过去（tidy 原则）。",
        ],
    }


def load_conclusions():
    return {
        "in_capture": [
            "现行输入链路 = 拍照识文 + 翻译/释义 + 生词采集；v5 输入板块已收尾，后续改动先读 04 区实现/QA。",
            "识图相关提示词与质量闸门在 lib/services/ 内，改前先 grep 现有实现。",
        ],
        "reader": [
            "现行阅读器 = C 方案（内页纸面三色 + 真实进度% + 零常驻按钮 + % 胶囊回顶/回底 + 追问抽屉只留两个快捷键）。",
            "详见 `04-.../前端/阅读器/READER-C-IMPLEMENT.md` 与 v2.27/v2.30 发布说明。",
        ],
        "mat_center": [
            "现行材料中心 = v5 频道化（首页大分区 → 二级频道）+ 书架双形态 + 封面图策略。",
            "后续改动以 03 区 V5 文档 + 04 区真机整改为准；封面抓取细节见 V4-MATERIAL-ART。",
        ],
        "mat_find": [
            "现行找材料 = 自由搜（原版名规划 + 严格相关性 + 二手补搜）+ 按需搜（AI 规划英文词）+ AI 改写兜底。",
            "AI 思考强度默认标准，可调快/标准/深入（v2.30）；AI 改写为作者口吻、知识型、覆盖优先。",
        ],
        "out_practice": [
            "现行输出 = A 纸面四阶 + 来源/年份/套数 + 四六级分桶 + 题库 + rubric 批改。",
            "详见 04 区 OUTPUT-IMPLEMENT 与 v2.27 发布说明。",
        ],
        "assist": [
            "现行助理 = B「每日简报」主语言 + A「诊断台」数据内页；五维现状 + 可编辑任务 + 有数字复盘。",
            "详见 04 区 ASSISTANT-MINE-IMPLEMENT 与 v2.27。",
        ],
        "mine": [
            "现行我的 = 名片（背景不糊）+ 统计/周报/错误档案/写译记录 + 关于三件套 + 开屏公告。",
            "关于三件套正文在 assets/about/，文献核验见 PHILOSOPHY-REFERENCES。",
        ],
        "visual": [
            "现行视觉 = 明亮果冻（v4 起）+ 用户自出 Logo + 开屏；页面级验收只用生产屏幕渲染。",
            "旧\"手搭预览图\"的做法已被否（V4-MISMATCH-AUDIT）。",
        ],
        "release": [
            "现行发布流程：build arm64 → 核 versionCode/versionName → sha256 + 桌面副本 + symbols → commit/tag → gh release → 应用内更新验收。",
            "发布说明统一放本域（release-notes-v*.md），格式规范见 `03-.../工程/规范文档/RELEASE-NOTES-FORMAT.md`。",
        ],
        "qa": [
            "现行验收口径 = 三重证据（file:line + 渲染图 read_image + 定向测试）+ 真机/内置更新验收。",
            "QA 报告是历史记录，不再作为待办清单执行；待办以现行 backlog/计划为准。",
        ],
        "plan": [
            "现行做法：根因 → 方案 → 用户选型 → 实施 → 定向测试 → 真机验收；旧任务板/交接文档只作历史。",
            "新对话接手先读 `docs/README.md` 与 04 区最新 HANDOVER，不要从旧 TASK-BOARD 开工。",
        ],
        "product": [
            "现行产品定位 = 2.0 学习系统（导师/材料/输出闭环）+ 视觉与输入重构已完成到 v5；二期 backlog 在 04 区。",
            "改产品前先读本域原则，避免开倒车。",
        ],
        "spec": [
            "现行规范文档只有本域几份；发布说明写法见 RELEASE-NOTES-FORMAT。",
            "文档导航统一走 `docs/README.md`。",
        ],
    }


def gen_domain_indexes():
    principles = load_principles()
    conclusions = load_conclusions()
    idx_dir = os.path.join(DOCS, "_功能域索引")
    os.makedirs(idx_dir, exist_ok=True)
    rows_by_domain = {}
    for bucket, domains in MAP.items():
        for dkey, files in domains.items():
            rel = DOMAINS[dkey]
            for f in files:
                name = os.path.basename(f)
                dest = os.path.join(DOCS, bucket, *rel.split("/"), name)
                if not os.path.isfile(dest):
                    continue
                text = read(dest)
                rows_by_domain.setdefault(dkey, []).append(
                    (bucket, rel, name, first_para(text), status_of(name, text))
                )
    for dkey, rows in rows_by_domain.items():
        rel = DOMAINS[dkey]
        out = [f"# {rel} · 功能域索引", "",
               "> 用法：先看下面「我的需求原则」，再按表找文件；结论/现状不明的直接看最后一节。", "",
               "## 我的需求原则（从用户原话/验收记录提取）", ""]
        for p in principles.get(dkey, ["（未找到明确的用户原则，按现行实现与验收文档为准）"]):
            out.append(f"- {p}")
        out += ["", "## 文档一览（按时间）", "",
                "| 时间区 | 文档 | 解决什么问题 | 结论 / 现状 |", "|---|---|---|---|"]
        for bucket, rel2, name, para, status in sorted(rows):
            out.append(f"| {bucket} | [{name}](../{bucket}/{rel2}/{name}) | {para} | {status} |")
        out += ["", "## 现行结论（整理时间：2026-12-05）", ""]
        for c in conclusions.get(dkey, ["（待补）"]):
            out.append(f"- {c}")
        write(os.path.join(idx_dir, dkey + ".md"), "\n".join(out) + "\n")
    return rows_by_domain


def gen_bucket_readmes():
    for bucket, domains in MAP.items():
        out = [f"# {bucket}", "",
               "> 时间区根目录只放这一份 README；文档在下面的功能域子目录里。", "",
               "## 本区文档", ""]
        for dkey, files in domains.items():
            rel = DOMAINS[dkey]
            out.append(f"### {rel}")
            for f in files:
                name = os.path.basename(f)
                out.append(f"- [{name}](./{rel}/{name})")
            out.append("")
        write(os.path.join(DOCS, bucket, "README.md"), "\n".join(out) + "\n")


def gen_horizontal(rows_by_domain):
    lines = ["# 横向索引 · 按功能域看各版本痕迹", "",
             "> 用途：改某个功能时，先在这里看它跨版本被改过几次、哪次翻车、现在该读哪份。",
             "> 路径：`docs/README.md` → 本文件 → `_功能域索引/<域>.md` → 具体文档。", "",
             "## 版本速览", "",
             "| 时间区 | 一句话 | 结局 |", "|---|---|---|",
             "| 01-2026-09_起步 | v1.9~v2.7 骨架/导师/材料中心/前端第一波 | 已发布，历史记录 |",
             "| 02-2026-10_材料与外刊 | v2.8~v2.13 材料中心、练习系统、AI 能力 | 已发布，历史记录 |",
             "| 03-2026-11上_前端升级与视觉 | v2.14~v2.26 V3 架构、V4 明亮果冻、V5 材料中心/书架/阅读器 | 已发布 |",
             "| 04-2026-11下_四主题整改与真机修复 | v2.27~v2.30 四主题升级、QA 复核、真机修复、文案瘦身 | 当前版本 2.30.0 |", "",
             "## 跨版本教训（最重要）", "",
             "- **视觉**：v2.24.0 只换皮 + 手搭预览图，被真机否；从此页面级验收只用生产屏幕渲染。",
             "- **找材料**：中文当检索词 → 0 条；`thinkingLevel:'output'` 非法被静默降级为 disabled（搜索一直没思考）；教训是参数合法性与\"原版名先规划\"。",
             "- **AI 改写**：先写成了第三人称书评 → 被用户否；现行是作者口吻重写原作、知识型、覆盖优先。",
             "- **文案/密度**：灰字重复解释堆叠导致\"看着累\"，v2.30 做了全 App 文案瘦身；新文案默认一句。",
             "- **发布**：小版本连发让用户疲劳；现行一次完整交付 + 应用内更新验收。", "",
             "## 各功能域", "",
             "| 域 | 跨版本痕迹 / 现行结论 |", "|---|---|"]
    for dkey in sorted(rows_by_domain, key=lambda k: DOMAINS[k]):
        lines.append(f"| {DOMAINS[dkey]} | [域索引](./_功能域索引/{dkey}.md)（需求原则 + 文档表 + 现行结论） |")
    lines += ["", "## 怎么用这份表", "",
              "1. 先看「跨版本教训」，避免重复翻车；",
              "2. 点进对应域的 `_功能域索引`，读「我的需求原则」和「现行结论」；",
              "3. 只在需要细节时再打开时间区里的具体文档；带历史横幅的只当记录。", ""]
    write(os.path.join(DOCS, "横向索引-按功能域看各版本痕迹.md"), "\n".join(lines) + "\n")


def gen_docs_readme(rows_by_domain):
    out = ["# ReadFlow / AI上外语 · 文档导航", "",
           "> 给下一个 agent 的唯一入口。**默认按这个顺序读**：本页 → 横向索引 → 域索引 → 具体文档。",
           "> 旧文档已经按「时间区 / 前端|后端|工程 / 功能域」重排；根目录 = 本文件 + 横向索引 + 4 个时间区 + `_功能域索引/` + `ui-preview/`。", "",
           "## 1. 先读什么", "",
           "1. `横向索引-按功能域看各版本痕迹.md` —— 跨版本教训 + 各域历史痕迹",
           "2. `_功能域索引/<域>.md` —— 该功能的「我的需求原则」+ 文档表 + 现行结论",
           "3. 需要具体细节时再打开时间区里的文档", "",
           "## 2. 时间区", "",
           "| 区 | 内容 | 入口 |", "|---|---|---|"]
    desc = {
        "01-2026-09_起步": "v1.9~v2.7 骨架 / 导师 / 材料中心 / 前端第一波",
        "02-2026-10_材料与外刊": "v2.8~v2.13 材料中心、练习系统、AI 能力",
        "03-2026-11上_前端升级与视觉": "v2.14~v2.26 V3 架构、V4 明亮果冻、V5 材料中心/书架/阅读器",
        "04-2026-11下_四主题整改与真机修复": "v2.27~v2.30 四主题升级、QA、真机修复、文案瘦身（当前）",
    }
    for b in BUCKETS:
        out.append(f"| {b} | {desc[b]} | [{b}](./{b}/README.md) |")
    out += ["", "## 3. 功能域索引", "",
            "| 域 | 索引 |", "|---|---|"]
    for dkey in sorted(rows_by_domain, key=lambda k: DOMAINS[k]):
        out.append(f"| {DOMAINS[dkey]} | [索引](./_功能域索引/{dkey}.md) |")
    out += ["", "## 4. 整理批次（2026-12）", "",
            "- 本次 tidy 的结果、报告、待办在 [`05-2026-12_整理/`](./05-2026-12_整理/README.md)。", "",
            "## 5. 图片/渲染图", "",
            "- 渲染图仍在 `ui-preview/real/`（按文件名/版本区分），索引见 `ui-preview/real/INDEX.md`。",
            "- 页面级验收只认**生产屏幕真实渲染**，不要用手搭示意图。", "",
            "## 6. 历史文档提醒", "",
            "带 `> ⚠️ 历史文档 · 不覆盖现行工作原则` 横幅的文档只是当时的记录，不要照着执行；",
            "现行做法看本页 + 横向索引 + 域索引的「现行结论」。", ""]
    write(os.path.join(DOCS, "README.md"), "\n".join(out) + "\n")


def fix_refs(moved):
    # 长的先替换，避免子串相互覆盖
    pairs = sorted(moved.items(), key=lambda kv: -len(kv[0]))
    exts = {".md"}
    changed = 0
    targets = [DOCS] + [os.path.join(ROOT, f) for f in ("README.md", "PLAN.md", "AGENTS.md")]
    for target in targets:
        if os.path.isfile(target):
            walk = [(os.path.dirname(target), [], [os.path.basename(target)])]
        elif os.path.isdir(target):
            walk = []
            for dirpath, dirnames, filenames in os.walk(target):
                if any(x in dirpath for x in (".git", "build", ".dart_tool", "_archive", "ui-preview")):
                    continue
                walk.append((dirpath, dirnames, filenames))
        else:
            continue
        for dirpath, dirnames, filenames in walk:
          for fn in filenames:
            if os.path.splitext(fn)[1].lower() not in exts:
                continue
            p = os.path.join(dirpath, fn)
            try:
                text = read(p)
            except Exception:
                continue
            new = text
            for old, dest in pairs:
                if old in new:
                    new = new.replace(old, dest)
            if new != text:
                write(p, new)
                changed += 1
    return changed


def archive_root_junk():
    os.makedirs(ARCH, exist_ok=True)
    scratch = os.path.join(ARCH, "root-scratch")
    os.makedirs(scratch, exist_ok=True)
    moved = 0
    for fn in os.listdir(ROOT):
        p = os.path.join(ROOT, fn)
        if not os.path.isfile(p):
            continue
        if re.match(r"^(_tmp|release_notes_v|软件声明-v1)", fn) or fn.endswith(".bak"):
            sh("git", "mv", p, os.path.join(scratch, fn))
            moved += 1
    for d in ("_refcheck", "_tmp_gate", ".research"):
        p = os.path.join(ROOT, d)
        if os.path.isdir(p):
            sh("git", "mv", p, os.path.join(ARCH, d.lstrip("_.")))
            moved += 1
    # 根 PLAN.md 若早于 2026-11 则归档
    plan = os.path.join(ROOT, "PLAN.md")
    if os.path.isfile(plan):
        mt = datetime.fromtimestamp(os.path.getmtime(plan))
        if mt < datetime(2026, 11, 1):
            sh("git", "mv", plan, os.path.join(ARCH, "root-旧计划-PLAN.md"))
            moved += 1
    return moved


def main():
    moved, banners = build_tree()
    print(f"moved={len(moved)} banners={len(banners)}")
    rows = gen_domain_indexes()
    gen_bucket_readmes()
    gen_horizontal(rows)
    gen_docs_readme(rows)
    changed = fix_refs(moved)
    print(f"refs-fixed-files={changed}")
    archived = archive_root_junk()
    print(f"archived-root-items={archived}")
    # 清理临时文件
    for tmp in (os.path.join(ROOT, "_tmp_tidy_heads.txt"),):
        if os.path.isfile(tmp):
            os.remove(tmp)
    print("domains:", ", ".join(sorted(rows)))


if __name__ == "__main__":
    main()
