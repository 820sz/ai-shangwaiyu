# -*- coding: utf-8 -*-
"""tidy §5 文档重排映射：文件名 → (时间区, 功能域键)。只移动不删除。"""

BUCKETS = [
    "01-2026-09_起步",
    "02-2026-10_材料与外刊",
    "03-2026-11上_前端升级与视觉",
    "04-2026-11下_四主题整改与真机修复",
]

DOMAINS = {
    "in_capture": "前端/输入/拍照识文",
    "reader": "前端/阅读器",
    "mat_center": "前端/材料/材料中心",
    "mat_find": "前端/材料/找材料",
    "out_practice": "前端/输出/四阶练习",
    "assist": "前端/助理",
    "mine": "前端/我的与设置",
    "visual": "前端/视觉与开屏",
    "release": "后端/发布与更新",
    "qa": "工程/质检与验收",
    "plan": "工程/计划与交接",
    "product": "工程/产品与路线",
    "spec": "工程/规范文档",
}

# bucket -> domain -> [docs 相对 docs/ 的路径（含子目录如 research/xx.md）]
MAP = {
    "01-2026-09_起步": {
        "release": [
            "release-notes-v1.9.0.md", "release-notes-v1.9.1.md",
            "release-notes-v2.0.0-preview.1.md", "release-notes-v2.0.0-preview.2.md",
            "release-notes-v2.0.0-preview.3.md", "release-notes-v2.0.0.md",
            "release-notes-v2.1.0.md", "release-notes-v2.2.0.md",
            "release-notes-v2.3.0.md", "release-notes-v2.3.1.md",
            "release-notes-v2.3.2.md", "release-notes-v2.3.3.md",
            "release-notes-v2.4.0.md", "release-notes-v2.5.0.md",
            "release-notes-v2.6.0.md", "release-notes-v2.7.0.md",
        ],
        "qa": ["CODE-REVIEW-2026-09-19.md"],
        "product": ["PLAN-2.0.md"],
        "plan": [
            "TASK-BOARD-2026-09-24.md", "TASK-BOARD-2.5.md",
            "TASK-BOARD-2026-09-28.md", "TASK-BOARD-2026-09-29.md",
        ],
    },
    "02-2026-10_材料与外刊": {
        "mat_center": ["SPEC-material-discovery-2026-10-01.md"],
        "release": [
            "release-notes-v2.8.0.md", "release-notes-v2.9.0.md",
            "release-notes-v2.10.0.md", "release-notes-v2.11.0.md",
            "release-notes-v2.12.0.md", "release-notes-v2.12.1.md",
            "release-notes-v2.13.0.md",
        ],
        "plan": [
            "TASK-BOARD-2026-10-01.md", "TASK-BOARD-2026-10-02.md",
            "HANDOFF-2.5.md", "TASK-BOARD-2026-10-04.md",
            "PROMPT-NEXT-SESSION.md",
        ],
        "product": ["FRONTEND-UPGRADE-PLAN.md"],
    },
    "03-2026-11上_前端升级与视觉": {
        "plan": [
            "HANDOFF-FRONTEND-UPGRADE.md", "HANDOFF-NEXT-SESSION.md",
            "HANDOFF-V4-CREATIVE.md", "TASK-BOARD-V3.md",
            "V4-PROGRESS-2026-11-04.md", "V4-TASK-BOARD-JELLY.md",
        ],
        "in_capture": ["research/input-ai.md", "V5-INPUT-STATUS.md"],
        "out_practice": ["research/output-and-tutor.md"],
        "qa": ["research/bugs.md", "AUDIT-v3-2026-11-02.md"],
        "reader": ["research/reader-translation.md", "V5-READER-DESIGNS.md"],
        "product": ["PLAN-V3.md"],
        "spec": ["RELEASE-NOTES-FORMAT.md"],
        "visual": [
            "V4-VISUAL-REDESIGN.md", "V4-ART-DIRECTION.md",
            "V4-JELLY-BUILD.md", "V4-MISMATCH-AUDIT.md",
        ],
        "mat_center": [
            "V4-MATERIAL-ART.md", "V5-MATERIAL-CENTER-ARCH.md",
            "V5-BOOKSHELF-REDESIGN.md", "V5-MATERIAL-CENTER-PLAN-2026-11-05.md",
        ],
        "release": [
            "release-notes-v2.14.0.md", "release-notes-v2.15.0.md",
            "release-notes-v2.16.0.md", "release-notes-v2.17.0.md",
            "release-notes-v2.18.0.md", "release-notes-v2.19.0.md",
            "release-notes-v2.20.0.md", "release-notes-v2.20.1.md",
            "release-notes-v2.21.0.md", "release-notes-v2.22.0.md",
            "release-notes-v2.23.0.md", "release-notes-v2.24.0.md",
            "release-notes-v2.24.1.md", "release-notes-v2.24.2.md",
            "release-notes-v2.25.0.md", "release-notes-v2.25.1.md",
            "release-notes-v2.25.2.md", "release-notes-v2.25.3.md",
            "release-notes-v2.26.0.md",
        ],
    },
    "04-2026-11下_四主题整改与真机修复": {
        "plan": [
            "PROMPT-NEXT-SESSION-2026-11-06.md", "HANDOVER-2026-11-06.md",
            "ROUND2-PLAN-2026-11-06.md", "IMPLEMENT-PLAN-2026-11-06.md",
            "ROUND3-PLAN-2026-11-07.md", "HANDOVER-2026-11-07.md",
        ],
        "qa": [
            "P2-AUDIT-2026-11-06.md", "QA-REPORT-2026-11-06.md",
            "ACCEPTANCE-2026-11-06.md", "QA-IMPLEMENT-ROUND1-REVERIFY.md",
            "QA-IMPLEMENT-find-material.md", "QA-IMPLEMENT-assist-mine.md",
            "QA-IMPLEMENT-output.md", "QA-IMPLEMENT-reader.md",
            "QA-IMPLEMENT-CHECKLISTS.md", "ACCEPTANCE-GUIDE-v2.27.0.md",
            "QA-IMPLEMENT-ROUND3.md",
        ],
        "reader": ["READER-REDESIGN-OPTIONS-2026-11-06.md", "READER-C-IMPLEMENT.md"],
        "out_practice": ["OUTPUT-REDESIGN-PLAN-2026-11-06.md", "OUTPUT-IMPLEMENT.md"],
        "assist": ["ASSISTANT-MINE-REDESIGN-2026-11-06.md", "ASSISTANT-MINE-IMPLEMENT.md"],
        "mat_find": ["FIND-MATERIAL-REDESIGN-2026-11-06.md", "FIND-MATERIAL-IMPLEMENT.md"],
        "mine": ["SOFTWARE-DECLARATION-NOTES.md", "PHILOSOPHY-REFERENCES.md"],
        "visual": ["SPLASH-LOGO-OPTIONS-2026-11-07.md", "LOGO-PROMPTS.md"],
        "product": ["NEXT-ROUND-BACKLOG-2026-11-07.md"],
        "release": [
            "release-notes-v2.27.0.md", "DELIVERY-v2.27.0.md",
            "release-notes-v2.28.0.md", "DELIVERY-v2.28.0.md",
            "release-notes-v2.28.1.md", "release-notes-v2.28.2.md",
            "release-notes-v2.28.3.md", "release-notes-v2.28.4.md",
            "release-notes-v2.29.0.md", "release-notes-v2.29.1.md",
            "release-notes-v2.29.2.md", "release-notes-v2.30.0.md",
        ],
    },
}
