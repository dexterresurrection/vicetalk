"""УСТАРЕЛО (правило владельца 03.12.2026): значки больше НЕ выбираются при сборке — ни по дате, ни флагом CV_ICONS.

Праздник — новогодние темы на выбор человека; значок программы следует теме во время работы; сборка одна и несёт
оба набора. Как подключить: XMAS.md, «Праздник — темы на выбор, значок по теме»; оба набора в программу —
python3 tools/cv_icon_sets.py (android | ico | png | web).
Файл оставлен, чтобы старые скрипты подготовки сборки не падали: icon_season() — всегда 'normal', pick() — всегда
обычные значки; CV_ICONS и CV_ICONS_DATE не учитываются.
"""
import sys


def _warn():
    print('cv_icon_season: устарело — значок выбирает программа по теме во время работы (XMAS.md)', file=sys.stderr)


def icon_season(today=None):
    _warn()
    return 'normal'


def pick(normal, xmas):
    """Всегда обычные значки: праздничные кладутся в сборку отдельным набором (tools/cv_icon_sets.py)."""
    _warn()
    return normal


if __name__ == '__main__':
    print(icon_season())
    sys.exit(0)
