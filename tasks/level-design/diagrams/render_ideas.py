from pathlib import Path
from math import atan2, cos, sin

from PIL import Image, ImageDraw, ImageFont


ROOT = Path(__file__).parent
FONTS = Path('/usr/share/fonts/truetype/dejavu')
image = Image.new('RGB', (1280, 1010), '#f5f7fa')
draw = ImageDraw.Draw(image)


def label(x, y, value, size=24, color='#243247', bold=False):
    font = 'DejaVuSans-Bold.ttf' if bold else 'DejaVuSans.ttf'
    draw.text((x, y), value, font=ImageFont.truetype(str(FONTS / font), size), fill=color)


def circle(x, y, radius, fill=None, outline=None, width=2):
    draw.ellipse((x - radius, y - radius, x + radius, y + radius), fill=fill, outline=outline, width=width)


def arrow(start, end, color='#718096', width=4):
    draw.line((start, end), fill=color, width=width)
    angle = atan2(end[1] - start[1], end[0] - start[0])
    head = [end] + [(end[0] - 14 * cos(angle + a), end[1] - 14 * sin(angle + a)) for a in (-0.5, 0.5)]
    draw.polygon(head, fill=color)


def card(top, title, lines):
    draw.rounded_rectangle((32, top, 1248, top + 250), radius=18, fill='white', outline='#d5dde7', width=2)
    draw.line((450, top + 28, 450, top + 222), fill='#e3e8ef', width=2)
    label(482, top + 30, title, 29, bold=True)
    for index, line in enumerate(lines):
        label(482, top + 91 + index * 42, line)


label(40, 25, 'Планета задаёт новое решение', 34, bold=True)
label(40, 76, '3 кандидата для отдельных проб · правила ещё не согласованы', 23, '#52647b')

card(130, 'P-02 · Пульсар', [
    'Выбрать фазу для прыжка.',
    'Сильнее поле → толще и ярче кольцо.',
    'Проба: «Выдох».',
])
for x, color, width in [(143, '#b2ced8', 3), (339, '#246c7c', 10)]:
    circle(x, 249, 67, outline=color, width=width)
    circle(x, 249, 40, fill='#dcecf0', outline='#246c7c')
    circle(x - 11, 240, 7, fill='#b2ced8')
arrow((216, 249), (263, 249))
label(105, 329, 'Слабо', 21)
label(292, 329, 'Сильно', 21)

card(398, 'P-03 · Стартовый сектор', [
    'Выбрать место отрыва для усиления.',
    'Герой вращается; дуга неподвижна.',
    'Проба: «Короткий путь».',
])
circle(225, 527, 63, fill='#e8e2f0', outline='#6a5792')
draw.arc((139, 441, 311, 613), 225, 315, fill='#6a5792', width=12)
for x in (209, 225, 241):
    draw.line(((x - 5, 433), (x, 426), (x + 5, 433)), fill='#6a5792', width=3)
circle(275, 477, 8, fill='#243247')
draw.arc((182, 484, 268, 570), 0, 160, fill='#9e8db6', width=3)
arrow((187, 549), (182, 532), '#9e8db6', 3)
arrow((288, 464), (330, 422), '#6a5792')
label(104, 605, 'Дуга = зона бонуса', 21)

card(666, 'P-04 · Планета-реле', [
    'Сделать крюк, чтобы открыть путь.',
    'Посадка включает пару порталов.',
    'Проба: «Включи мост».',
])
circle(145, 787, 58, fill='#dfede7', outline='#34755e')
draw.rounded_rectangle((115, 773, 152, 796), radius=8, outline='#34755e', width=4)
draw.rounded_rectangle((139, 783, 176, 806), radius=8, outline='#34755e', width=4)
arrow((216, 787), (291, 787), '#34755e')
draw.ellipse((312, 743, 354, 831), outline='#34755e', width=6)
draw.ellipse((369, 743, 411, 831), outline='#34755e', width=6)
label(83, 865, 'Посадка', 21)
label(286, 865, 'Пара открыта', 19)

label(40, 945, 'Схемы поведения, не игровые ассеты. Управление: удержать → отпустить.', 23, '#52647b')
image.save(ROOT / 'planet-ideas.png')
