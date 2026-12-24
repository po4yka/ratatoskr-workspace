"""Synthetic pages of the reading path profile, with the text that a reader must see and the answer
that the scripted model gives.

The page server renders `blocks` as HTML. The scenario compares the same `blocks` with what Edge
returns, after the Extractor decoded and parsed the HTML and Knowledge stored the document. All
content is invented.
"""
import html
import json
from dataclasses import dataclass, field

HOST = "pages.reading-path.example"


@dataclass(frozen=True)
class KeyPoint:
    """`fragment` is a piece of the block that the key point cites."""

    text: str
    fragment: str


@dataclass(frozen=True)
class Page:
    path: str
    language: str
    title: str
    blocks: list
    summary: str
    key_points: list
    charset: str = "utf-8"
    # The scripted model keeps the first call open until the scenario releases it.
    hold: bool = False
    # The first answer of the scripted model breaks the contract, so Knowledge asks once more.
    refuse_first: bool = False
    url: str = field(init=False)

    def __post_init__(self):
        object.__setattr__(self, "url", f"http://{HOST}{self.path}")

    def html(self):
        """The bytes of the page in its own encoding."""
        body = "\n".join(_render(block) for block in self.blocks)
        return (
            f'<!doctype html>\n<html lang="{self.language}">\n<head>\n'
            f'<meta http-equiv="Content-Type" content="text/html; charset={self.charset}">\n'
            f"<title>{html.escape(self.title)}</title>\n</head>\n<body>\n<article>\n{body}\n</article>\n</body>\n</html>\n"
        ).encode(self.charset)

    def text(self):
        return json.dumps([self.title, self.blocks], ensure_ascii=False)


def heading(level, text):
    return {"kind": "heading", "level": level, "text": text}


def paragraph(text):
    return {"kind": "paragraph", "text": text}


def quote(text):
    return {"kind": "quote", "text": text}


def code(language, text):
    return {"kind": "code", "language": language, "text": text}


def listing(ordered, *items):
    return {"kind": "list", "ordered": ordered, "items": [{"depth": depth, "text": text} for depth, text in items]}


def table(header, *rows):
    return {"kind": "table", "header": header, "rows": [list(row) for row in rows]}


def _render(block):
    kind = block["kind"]
    if kind == "heading":
        return f"<h{block['level']}>{html.escape(block['text'])}</h{block['level']}>"
    if kind == "paragraph":
        return f"<p>{html.escape(block['text'])}</p>"
    if kind == "quote":
        return f"<blockquote><p>{html.escape(block['text'])}</p></blockquote>"
    if kind == "code":
        return f'<pre><code class="language-{block["language"]}">{html.escape(block["text"])}</code></pre>'
    if kind == "table":
        head = "".join(f"<th>{html.escape(cell)}</th>" for cell in block["header"])
        rows = "".join("<tr>" + "".join(f"<td>{html.escape(cell)}</td>" for cell in row) + "</tr>" for row in block["rows"])
        return f"<table><thead><tr>{head}</tr></thead><tbody>{rows}</tbody></table>"
    tag = "ol" if block["ordered"] else "ul"
    parts, depth = [f"<{tag}>"], 0
    for index, item in enumerate(block["items"]):
        if item["depth"] > depth:
            parts.append(f"<{tag}>")
        elif index:
            parts.append("</li>" + f"</{tag}></li>" * (depth - item["depth"]))
        depth = item["depth"]
        parts.append(f"<li>{html.escape(item['text'])}")
    parts.append("</li>" + f"</{tag}></li>" * depth + f"</{tag}>")
    return "".join(parts)


RU_BREAD = Page(
    path="/ru/bread.html",
    charset="windows-1251",
    language="ru",
    title="Ржаной хлеб на закваске",
    blocks=[
        heading(1, "Ржаной хлеб на закваске"),
        paragraph("Закваска — это мука и вода, в которых живут дрожжи и молочнокислые бактерии. Её кормят каждый день, и через неделю она поднимает тесто без покупных дрожжей."),
        paragraph("Ниже — порядок работы, расчёт муки и таблица температур. Числа придуманы для проверки: «настоящий» пекарь возьмёт свои."),
        heading(2, "Порядок работы"),
        listing(
            False,
            (0, "Вечером подготовить опару"),
            (1, "200 г ржаной муки"),
            (1, "200 г воды, 28 °C"),
            (0, "Утром замесить тесто"),
            (0, "Печь на камне № 2"),
        ),
        heading(2, "Расчёт муки"),
        paragraph("Функция считает, сколько муки уйдёт на несколько буханок:"),
        code("python", "def мука(буханок, на_одну=450):\n    # запас — десятая часть\n    всего = буханок * на_одну\n\n    return всего * 1.1"),
        heading(2, "Температура"),
        table(["Этап", "Часы", "Градусы"], ("Опара", "12", "28"), ("Расстойка", "2", "32"), ("Выпечка", "1", "230")),
        quote("Хлеб не любит спешки — и ещё меньше любит открытую духовку."),
        paragraph("Готовый хлеб остывает на решётке не меньше трёх часов, иначе мякиш останется липким."),
    ],
    summary="Статья объясняет, как испечь ржаной хлеб без покупных дрожжей: с опарой, расчётом муки и режимом печи.",
    key_points=[
        KeyPoint("Расстойка длится два часа при 32 градусах.", "Расстойка"),
        KeyPoint("Функция закладывает запас муки в десятую часть.", "на_одну=450"),
        KeyPoint("На опару идёт двести граммов муки.", "200 г ржаной муки"),
    ],
)

EN_SOURDOUGH = Page(
    path="/en/sourdough.html",
    language="en",
    title="Keeping a rye starter alive",
    blocks=[
        heading(1, "Keeping a rye starter alive"),
        paragraph("A sourdough starter is flour and water in which wild yeast has settled. It wants fresh flour once a day and a warm shelf."),
        paragraph("A sleepy starter smells of vinegar. Two feedings in a row wake it up, and the dough rises again."),
        paragraph("Before a baking day the starter doubles in four hours. If it does not, the bread will be flat."),
        paragraph("A spoon of starter dries well on paper and keeps for a year in a jar."),
    ],
    summary="How to feed, wake and store a rye starter between two baking days.",
    key_points=[KeyPoint("Two feedings in a row wake a sleepy starter.", "Two feedings in a row")],
)

EN_SATURN = Page(
    path="/en/saturn.html",
    language="en",
    title="How Saturn keeps its rings",
    blocks=[
        heading(1, "How Saturn keeps its rings"),
        paragraph("The rings of Saturn are ice and dust on their own orbits. Close to the planet a piece moves faster than one farther out."),
        paragraph("Small moons run along the edges of the rings and push stray pieces back, so the edges stay sharp."),
        paragraph("Seen from the side the rings nearly vanish, because they are far thinner than they are wide."),
        paragraph("Dust falls onto the planet all the time, so the rings of today will not last for ever."),
    ],
    summary="Why the rings of Saturn stay thin and sharp, and why they will not last.",
    key_points=[KeyPoint("Small moons keep the edges of the rings sharp.", "Small moons run along")],
)

RU_TEA = Page(
    path="/ru/tea.html",
    language="ru",
    title="Как заварить улун проливами",
    blocks=[
        heading(1, "Как заварить улун проливами"),
        paragraph("Улун раскрывается не сразу: один и тот же лист заваривают много раз, и каждый пролив чуть длиннее прошлого."),
        paragraph("Посуда нужна маленькая, а вода — горячая. Первый пролив только будит лист, его сливают."),
        heading(2, "Что приготовить"),
        listing(
            True,
            (0, "Чайник на 150 мл"),
            (0, "Чай"),
            (1, "5 г листа"),
            (1, "вода 95 °C"),
            (0, "Чашки"),
        ),
        paragraph("Время пролива растёт по простому правилу:"),
        code("javascript", "const секунды = (пролив) => {\n    if (пролив === 1) return 5;\n    return 10 + пролив * 5;\n};"),
        table(["Пролив", "Секунды"], ("1", "5"), ("2", "20"), ("3", "25")),
        quote("Лучше лишний раз пролить, чем один раз передержать."),
        paragraph("Если чай горчит, время сокращают на треть, а лист оставляют тем же."),
    ],
    summary="Короткая инструкция: сколько брать листа, какой водой заваривать и как удлинять каждый пролив.",
    key_points=[
        KeyPoint("Третий пролив длится двадцать пять секунд.", '"25"'),
        KeyPoint("Правило времени записано функцией.", "10 + пролив * 5"),
        KeyPoint("Нужно пять граммов листа.", "5 г листа"),
    ],
)

EN_TIDES = Page(
    path="/en/tides.html",
    language="en",
    title="Why the tide comes twice a day",
    blocks=[
        heading(1, "Why the tide comes twice a day"),
        paragraph("The sea bulges on the side that faces the Moon and on the side that looks away from it."),
        paragraph("The coast turns through both bulges in a little more than a day, so the water rises twice."),
        paragraph("Narrow bays make the tide higher, and wide shelves make it late."),
        paragraph("Twice a month the Sun helps, and the water climbs higher than usual."),
    ],
    summary="This summary must never be stored: its capture is cancelled.",
    key_points=[KeyPoint("The water rises twice in a day.", "the water rises twice")],
    hold=True,
    refuse_first=True,
)

EN_LIGHTHOUSE = Page(
    path="/en/lighthouse.html",
    language="en",
    title="The lamp of an old lighthouse",
    blocks=[
        heading(1, "The lamp of an old lighthouse"),
        paragraph("The lamp of the lighthouse is small. A ring of glass prisms bends its light into one flat beam."),
        paragraph("A clockwork turned the lens, and the keeper wound the clockwork every four hours."),
        paragraph("Each lighthouse had its own rhythm of flashes, so a captain knew which one it was."),
        paragraph("When fog hid the beam, the keeper rang a bell instead."),
    ],
    summary="How prisms, a clockwork and a keeper made a small lamp visible from far away.",
    key_points=[KeyPoint("Each lighthouse had its own rhythm.", "its own rhythm of flashes")],
    refuse_first=True,
)

PAGES = [RU_BREAD, EN_SOURDOUGH, EN_SATURN, RU_TEA, EN_TIDES, EN_LIGHTHOUSE]

# Two forms of a word that the texts hold in other forms only. The second one is for the search while
# the embeddings fail, so that no earlier answer can serve it.
QUERY = "закваской"
QUERY_WITHOUT_EMBEDDINGS = "закваску"

# The whole "knowledge" of the fake embeddings: the stems of one row share one direction. It stands for
# a multilingual model and says nothing about the quality of a real one.
CONCEPTS = [
    ("закваск", "хлеб", "тест", "мук", "опар", "sourdough", "starter", "bread", "dough", "flour", "baking"),
    ("saturn", "ring", "planet", "orbit", "moons"),
    ("чай", "чаш", "улун", "завар", "пролив"),
    ("tide", "sea", "water", "coast", "bays"),
    ("lamp", "lighthouse", "lens", "beam", "keeper"),
]
