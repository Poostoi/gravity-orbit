from pathlib import Path

from PIL import Image, ImageDraw, ImageFont


ROOT = Path(__file__).parent
FONT = Path('/usr/share/fonts/truetype/dejavu')
image = Image.new('RGB', (1280, 650), '#f5f7fa')
draw = ImageDraw.Draw(image)


def text(x, y, value, size=24, color='#243247', bold=False):
    name = 'DejaVuSans-Bold.ttf' if bold else 'DejaVuSans.ttf'
    draw.text((x, y), value, font=ImageFont.truetype(str(FONT / name), size), fill=color)


def card(x, y, number, title, description, accent):
    draw.rounded_rectangle((x, y, x + 558, y + 148), radius=16, fill='white', outline='#d5dde7', width=2)
    draw.rounded_rectangle((x + 20, y + 20, x + 126, y + 62), radius=8, fill=accent)
    text(x + 32, y + 25, number, 22, 'white', True)
    text(x + 146, y + 24, title, 26, bold=True)
    text(x + 24, y + 88, description, 23)


def arrow(points):
    draw.line(points, fill='#718096', width=4)
    x, y = points[-1]
    px, py = points[-2]
    if x > px:
        head = [(x, y), (x - 12, y - 7), (x - 12, y + 7)]
    elif x < px:
        head = [(x, y), (x + 12, y - 7), (x + 12, y + 7)]
    else:
        head = [(x, y), (x - 7, y - 12), (x + 7, y - 12)]
    draw.polygon(head, fill='#718096')


text(48, 30, 'Gravity Orbit · развитие прототипа', 32, bold=True)
text(48, 78, 'ПРЕДЛОЖЕНИЕ  /  один блок — один новый вопрос игрока', 20, '#52647b')
card(48, 128, '01–05', 'Выбираю путь', 'Направление · сила · фонари', '#246c7c')
card(674, 128, '06–10', 'Ловлю момент', 'Астероид · поездка · пересадка', '#246c7c')
arrow([(608, 202), (666, 202)])

draw.rounded_rectangle((48, 306, 1232, 374), radius=12, fill='#e5eef7')
text(73, 324, 'После 10: показ друзьям → правки → решение о продолжении', 25, '#244a70', True)
arrow([(954, 277), (954, 300)])
arrow([(954, 375), (954, 399)])

card(674, 408, '11–15', 'Меняю маршрут', 'Пара порталов · вход · выход', '#6a5792')
card(48, 408, '16–20', 'Собираю вместе', 'Знакомые приёмы · новые ситуации', '#6a5792')
arrow([(668, 482), (614, 482)])
text(48, 591, 'Удержать пробел → зарядить → отпустить. Новых кнопок нет.', 25, bold=True)
image.save(ROOT / 'progression.png')
