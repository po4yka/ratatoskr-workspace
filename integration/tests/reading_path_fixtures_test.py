"""Checks that the synthetic content of the reading path profile can prove what the profile claims.

A page that is valid UTF-8 would pass with a wrong decoder, and a query that repeats a word of the
text would pass without stemming. These tests fail when an edit of the content removes such a property.
"""
import json
import math
import pathlib
import re
import sys
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "fixtures" / "reading-path"))

import content  # noqa: E402
import fakes  # noqa: E402


def words(text):
    return set(re.findall(r"\w+", text.lower()))


def cosine(left, right):
    return sum(a * b for a, b in zip(left, right)) / (math.hypot(*left) * math.hypot(*right))


class Pages(unittest.TestCase):
    def test_the_old_encoding_is_necessary_and_declared(self):
        page = content.RU_BREAD
        self.assertEqual(page.charset, "windows-1251")
        with self.assertRaises(UnicodeDecodeError):
            page.html().decode("utf-8")
        self.assertIn(b"charset=windows-1251", page.html())
        self.assertIn(page.title, page.html().decode("windows-1251"))

    def test_the_structured_pages_hold_every_kind_of_block(self):
        for page in (content.RU_BREAD, content.RU_TEA):
            kinds = {block["kind"] for block in page.blocks}
            self.assertLessEqual({"heading", "paragraph", "list", "code", "table", "quote"}, kinds)
            depths = {item["depth"] for block in page.blocks if block["kind"] == "list" for item in block["items"]}
            self.assertEqual(depths, {0, 1})
            code = next(block["text"] for block in page.blocks if block["kind"] == "code")
            self.assertRegex(code, r"\n    \S")

    def test_pages_have_distinct_paths_and_titles(self):
        self.assertEqual(len({page.path for page in content.PAGES}), len(content.PAGES))
        self.assertEqual(len({page.title for page in content.PAGES}), len(content.PAGES))


class Queries(unittest.TestCase):
    def test_the_queries_repeat_no_word_of_any_page(self):
        for query in (content.QUERY, content.QUERY_WITHOUT_EMBEDDINGS):
            for page in content.PAGES:
                self.assertFalse(words(query) & words(page.text()), f"{query} is a word of {page.path}")

    def test_the_english_text_holds_no_cyrillic(self):
        self.assertNotRegex(content.EN_SOURDOUGH.text(), r"[а-яё]")

    def test_the_meaning_joins_the_languages_and_leaves_the_decoy(self):
        query = fakes.meaning(content.QUERY)
        same = cosine(query, fakes.meaning(content.EN_SOURDOUGH.text()))
        decoy = cosine(query, fakes.meaning(content.EN_SATURN.text()))
        self.assertGreater(same, 0.9)
        self.assertLess(decoy, 0.3)

    def test_every_vector_has_the_stored_size_and_a_direction(self):
        for text in ("", "nothing known", content.QUERY):
            vector = fakes.meaning(text)
            self.assertEqual(len(vector), 1536)
            self.assertAlmostEqual(math.hypot(*vector), 1.0)


class ScriptedModel(unittest.TestCase):
    def prompt(self, page):
        lines = [f"title: {json.dumps(page.title, ensure_ascii=False)}", f'language: "{page.language}"']
        lines += [f"block {index} {block['kind']}: {json.dumps(block, ensure_ascii=False)}" for index, block in enumerate(page.blocks)]
        return "\n".join(lines) + "\n"

    def test_every_key_point_cites_the_block_that_holds_its_fragment(self):
        for page in content.PAGES:
            answer, missing = fakes.answer(self.prompt(page), page)
            self.assertEqual(missing, [])
            self.assertEqual(answer["summary"], page.summary)
            for point, expected in zip(answer["key_points"], page.key_points, strict=True):
                (index,) = point["source_block_indexes"]
                self.assertIn(expected.fragment, json.dumps(page.blocks[index], ensure_ascii=False))

    def test_a_block_that_did_not_arrive_is_named(self):
        page = content.RU_BREAD
        prompt = "\n".join(line for line in self.prompt(page).splitlines() if " table: " not in line)
        _, missing = fakes.answer(prompt, page)
        self.assertEqual(missing, [page.key_points[0].fragment])

    def test_the_cancelled_page_and_its_control_get_the_same_refused_first_answer(self):
        self.assertTrue(content.EN_TIDES.hold and content.EN_TIDES.refuse_first)
        self.assertTrue(content.EN_LIGHTHOUSE.refuse_first and not content.EN_LIGHTHOUSE.hold)


if __name__ == "__main__":
    unittest.main()
