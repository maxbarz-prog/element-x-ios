#!/usr/bin/env python3
"""Fills in Freeway's app text in other languages with Claude.

For every language below it translates, from the English files, whatever that language is missing:
Localizable.strings, Localizable.stringsdict (plurals) and Freeway.strings. InfoPlist.strings (the
iPhone permission prompts) is always redone, so its wording stays in step with English. Existing
translations are kept. Results are written to OUT_DIR as <locale>.lproj folders, ready to copy over
ElementX/Resources/Localizations.

    pip install anthropic
    ant auth login   # or set ANTHROPIC_API_KEY
    python3 freeway_translate_ui.py ElementX/Resources/Localizations out --dry-run   # counts and cost estimate only
    python3 freeway_translate_ui.py ElementX/Resources/Localizations out             # all languages
    python3 freeway_translate_ui.py ElementX/Resources/Localizations out --locales th,he --model claude-sonnet-5-5

Every translated string must keep the English placeholders (%1$@, %d, ...) exactly; any that doesn't
falls back to English and is listed in OUT_DIR/report.txt.
"""

import argparse
import concurrent.futures
import json
import os
import plistlib
import re
import sys
import threading
from collections import Counter

# The app's languages: lproj folder name -> English name (for the prompt).
LANGUAGES = {
    "af": "Afrikaans", "sq": "Albanian", "am": "Amharic", "ar": "Arabic", "hy": "Armenian", "az": "Azerbaijani",
    "eu": "Basque", "be": "Belarusian", "bn": "Bengali", "bs": "Bosnian", "bg": "Bulgarian", "my": "Burmese",
    "yue": "Cantonese (written colloquial Cantonese, Traditional characters)", "ca": "Catalan",
    "zh-Hans": "Chinese (Simplified)", "zh-Hant-TW": "Chinese (Traditional, Taiwan)", "hr": "Croatian",
    "cs": "Czech", "da": "Danish", "nl": "Dutch", "en-US": "English (United States)", "et": "Estonian",
    "fil": "Filipino", "fi": "Finnish", "fr": "French", "gl": "Galician", "ka": "Georgian", "de": "German",
    "el": "Greek", "gu": "Gujarati", "ha": "Hausa", "he": "Hebrew", "hi": "Hindi", "hu": "Hungarian",
    "is": "Icelandic", "ig": "Igbo", "id": "Indonesian", "ga": "Irish", "it": "Italian", "ja": "Japanese",
    "kn": "Kannada", "kk": "Kazakh", "km": "Khmer", "ko": "Korean", "ky": "Kyrgyz", "lo": "Lao", "lv": "Latvian",
    "lt": "Lithuanian", "mk": "Macedonian", "ms": "Malay", "ml": "Malayalam", "mt": "Maltese", "mr": "Marathi",
    "mn": "Mongolian", "ne": "Nepali", "nb": "Norwegian Bokmål", "ps": "Pashto", "fa": "Persian", "pl": "Polish",
    "pt": "Portuguese (Portugal)", "pt-BR": "Portuguese (Brazil)", "pa": "Punjabi", "ro": "Romanian",
    "ru": "Russian", "sr": "Serbian (Cyrillic)", "si": "Sinhala", "sk": "Slovak", "sl": "Slovenian",
    "so": "Somali", "es": "Spanish", "sw": "Swahili", "sv": "Swedish", "tg": "Tajik", "ta": "Tamil",
    "te": "Telugu", "th": "Thai", "tr": "Turkish", "tk": "Turkmen", "uk": "Ukrainian", "ur": "Urdu",
    "uz": "Uzbek", "vi": "Vietnamese", "cy": "Welsh", "xh": "Xhosa", "yo": "Yoruba", "zu": "Zulu",
}

# $ per million tokens (input, output), to print what a run cost.
PRICES = {"claude-opus-5-5": (4.0, 20.0), "claude-sonnet-5-5": (2.0, 10.0), "claude-haiku-5-5": (0.10, 0.50)}

PLACEHOLDER = re.compile(r"%(?:\d+\$)?(?:@|ld|lld|lu|d|i|u|f|s|x|c)|%#@\w+@|%%")
STRINGS_LINE = re.compile(r'^\s*"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;')
CHUNK = 120

SYSTEM = """You translate the interface text of Freeway, an iPhone messaging app in which everyone writes in \
their own language and reads every message translated into theirs.

Translate each English string into {language} ({code}), as a well-made native app in that language would \
phrase it: natural, short and friendly, not literal. Rules:
- Keep every placeholder exactly as written and the same number of times: %1$@, %2$@, %1$d, %d, %@, %%, \
%#@COUNT@ and similar. You may reorder them to suit the grammar.
- Keep "Freeway" as is. "Chat" means a conversation; "group" means a group chat.
- Keep line breaks, emoji and punctuation such as ellipses where they make sense in {language}.
- Button labels and titles stay short; don't add words the English doesn't have.
- Return every key you were given, with its translation."""

STRINGS_SCHEMA = {
    "type": "object",
    "properties": {"translations": {"type": "array", "items": {
        "type": "object",
        "properties": {"key": {"type": "string"}, "value": {"type": "string"}},
        "required": ["key", "value"], "additionalProperties": False}}},
    "required": ["translations"], "additionalProperties": False,
}

PLURAL_SCHEMA = {
    "type": "object",
    "properties": {"entries": {"type": "array", "items": {
        "type": "object",
        "properties": {
            "key": {"type": "string"},
            "variables": {"type": "array", "items": {
                "type": "object",
                "properties": {
                    "name": {"type": "string"},
                    "forms": {"type": "array", "items": {
                        "type": "object",
                        "properties": {
                            "category": {"type": "string", "enum": ["zero", "one", "two", "few", "many", "other"]},
                            "text": {"type": "string"}},
                        "required": ["category", "text"], "additionalProperties": False}}},
                "required": ["name", "forms"], "additionalProperties": False}}},
        "required": ["key", "variables"], "additionalProperties": False}}},
    "required": ["entries"], "additionalProperties": False,
}


def unescape(value: str) -> str:
    return re.sub(r'\\(.)', lambda m: {"n": "\n", "t": "\t"}.get(m.group(1), m.group(1)), value)


def escape(value: str) -> str:
    return value.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\t", "\\t")


def read_strings(path: str) -> dict[str, str]:
    if not os.path.exists(path):
        return {}
    entries = {}
    with open(path, encoding="utf-8") as file:
        for line in file:
            match = STRINGS_LINE.match(line)
            if match:
                entries[unescape(match.group(1))] = unescape(match.group(2))
    return entries


def write_strings(path: str, entries: dict[str, str]) -> None:
    with open(path, "w", encoding="utf-8") as file:
        for key, value in entries.items():
            file.write(f'"{escape(key)}" = "{escape(value)}";\n')


def placeholders(text: str) -> Counter:
    return Counter(PLACEHOLDER.findall(text))


class Translator:
    def __init__(self, model: str, dry_run: bool):
        self.model = model
        self.dry_run = dry_run
        self.usage = Counter()
        self.lock = threading.Lock()
        if not dry_run:
            import anthropic
            self.client = anthropic.Anthropic()

    def ask(self, system: str, payload: dict, schema: dict) -> dict:
        request = json.dumps(payload, ensure_ascii=False)
        if self.dry_run:
            with self.lock:  # Rough estimate: about 3.5 characters per token; output a little longer than input.
                self.usage["input"] += len(system + request) // 3.5
                self.usage["output"] += int(len(request) // 3.5 * 1.4)
            return {}
        params = dict(model=self.model, max_tokens=16000, system=system,
                      messages=[{"role": "user", "content": request}],
                      output_config={"effort": "low", "format": {"type": "json_schema", "schema": schema}})
        if self.model in ("claude-opus-5-5", "claude-sonnet-5-5"):
            # On a policy decline the API retries on a fallback model inside the same call.
            response = self.client.beta.messages.create(**params, betas=["server-side-fallback-2026-07-01"],
                                                        fallbacks="default")
        else:
            response = self.client.messages.create(**params)
        with self.lock:
            self.usage["input"] += response.usage.input_tokens
            self.usage["output"] += response.usage.output_tokens
        if response.stop_reason != "end_turn":
            raise RuntimeError(f"stopped: {response.stop_reason}")
        text = next(block.text for block in response.content if block.type == "text")
        return json.loads(text)

    def cost(self) -> float:
        price_in, price_out = PRICES.get(self.model, (4.0, 20.0))
        return self.usage["input"] / 1e6 * price_in + self.usage["output"] / 1e6 * price_out


def translate_strings(translator: Translator, locale: str, english: dict[str, str], report: list) -> dict[str, str]:
    system = SYSTEM.format(language=LANGUAGES[locale], code=locale)
    keys = list(english)
    result = {}
    for start in range(0, len(keys), CHUNK):
        chunk = {key: english[key] for key in keys[start:start + CHUNK]}
        try:
            answer = translator.ask(system, chunk, STRINGS_SCHEMA)
        except Exception as error:  # A failed chunk stays English; the report says so.
            report.append(f"{locale}: chunk {start} failed ({error}); left in English")
            answer = {}
        got = {item["key"]: item["value"] for item in answer.get("translations", [])}
        for key, source in chunk.items():
            value = got.get(key)
            if value is None or placeholders(value) != placeholders(source):
                if not translator.dry_run:
                    report.append(f"{locale}: {key} kept in English (missing or placeholders changed)")
                value = source
            result[key] = value
    return result


def translate_plurals(translator: Translator, locale: str, english: dict, report: list) -> dict:
    system = SYSTEM.format(language=LANGUAGES[locale], code=locale) + (
        "\n\nThese are plural forms. For each variable give the forms {language} needs, using the Unicode CLDR "
        "plural categories for {language} (always include \"other\").").format(language=LANGUAGES[locale])
    keys = list(english)
    result = {}
    for start in range(0, len(keys), 40):
        chunk = {}
        for key in keys[start:start + 40]:
            entry = english[key]
            chunk[key] = {name: {cat: text for cat, text in spec.items() if not cat.startswith("NSString")}
                          for name, spec in entry.items() if isinstance(spec, dict)}
        try:
            answer = translator.ask(system, chunk, PLURAL_SCHEMA)
        except Exception as error:
            report.append(f"{locale}: plurals chunk {start} failed ({error}); left in English")
            answer = {}
        got = {item["key"]: item for item in answer.get("entries", [])}
        for key in chunk:
            entry = english[key]
            translated = dict(entry)
            item = got.get(key)
            ok = item is not None
            if ok:
                for variable in item["variables"]:
                    spec = entry.get(variable["name"])
                    if not isinstance(spec, dict):
                        ok = False
                        break
                    forms = {form["category"]: form["text"] for form in variable["forms"]}
                    other = spec.get("other", "")
                    # A form may leave out the number (e.g. "one message"), but nothing else may change.
                    allowed = placeholders(other)
                    if "other" not in forms or any(placeholders(text) - allowed for text in forms.values()) \
                            or placeholders(forms["other"]) != allowed:
                        ok = False
                        break
                    new_spec = {k: v for k, v in spec.items() if k.startswith("NSString")}
                    new_spec.update(forms)
                    translated[variable["name"]] = new_spec
            if not ok:
                if not translator.dry_run:
                    report.append(f"{locale}: plural {key} kept in English")
                translated = entry
            result[key] = translated
    return result


def process_locale(translator: Translator, source_dir: str, out_dir: str, locale: str,
                   english: dict, report: list) -> None:
    existing_dir = os.path.join(source_dir, f"{locale}.lproj")
    target_dir = os.path.join(out_dir, f"{locale}.lproj")
    os.makedirs(target_dir, exist_ok=True)

    for name in ("Localizable.strings", "Freeway.strings"):
        current = read_strings(os.path.join(existing_dir, name))
        missing = {key: value for key, value in english[name].items() if key not in current}
        if missing:
            current.update(translate_strings(translator, locale, missing, report))
            # English order, so files stay easy to compare.
            ordered = {key: current[key] for key in english[name] if key in current}
            write_strings(os.path.join(target_dir, name), ordered)

    write_strings(os.path.join(target_dir, "InfoPlist.strings"),
                  translate_strings(translator, locale, english["InfoPlist.strings"], report))

    plural_path = os.path.join(existing_dir, "Localizable.stringsdict")
    current_plurals = {}
    if os.path.exists(plural_path):
        with open(plural_path, "rb") as file:
            current_plurals = plistlib.load(file)
    missing_plurals = {key: value for key, value in english["Localizable.stringsdict"].items()
                       if key not in current_plurals}
    if missing_plurals:
        current_plurals.update(translate_plurals(translator, locale, missing_plurals, report))
        with open(os.path.join(target_dir, "Localizable.stringsdict"), "wb") as file:
            plistlib.dump(current_plurals, file, sort_keys=True)
    print(f"{locale}: done", flush=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("localizations", help="ElementX/Resources/Localizations")
    parser.add_argument("out", help="where to write the <locale>.lproj folders")
    parser.add_argument("--locales", help="comma-separated lproj names (default: every language in this script)")
    parser.add_argument("--model", default="claude-opus-5-5")
    parser.add_argument("--dry-run", action="store_true", help="count strings and estimate cost without calling Claude")
    args = parser.parse_args()

    english_dir = os.path.join(args.localizations, "en.lproj")
    with open(os.path.join(english_dir, "Localizable.stringsdict"), "rb") as file:
        english_plurals = plistlib.load(file)
    english = {
        "Localizable.strings": read_strings(os.path.join(english_dir, "Localizable.strings")),
        "Freeway.strings": read_strings(os.path.join(english_dir, "Freeway.strings")),
        "InfoPlist.strings": read_strings(os.path.join(english_dir, "InfoPlist.strings")),
        "Localizable.stringsdict": english_plurals,
    }
    locales = args.locales.split(",") if args.locales else [code for code in LANGUAGES if code != "en"]
    unknown = [code for code in locales if code not in LANGUAGES]
    if unknown:
        sys.exit(f"Unknown locales: {', '.join(unknown)}")

    translator = Translator(args.model, args.dry_run)
    report: list[str] = []
    os.makedirs(args.out, exist_ok=True)
    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
        futures = [pool.submit(process_locale, translator, args.localizations, args.out, code, english, report)
                   for code in locales]
        for future in concurrent.futures.as_completed(futures):
            future.result()

    with open(os.path.join(args.out, "report.txt"), "w", encoding="utf-8") as file:
        file.write("\n".join(sorted(report)) + "\n")
    label = "Estimated" if args.dry_run else "Actual"
    print(f"{label} tokens: {int(translator.usage['input']):,} in, {int(translator.usage['output']):,} out; "
          f"about ${translator.cost():.2f} with {args.model}")
    print(f"{len(report)} strings kept in English (see report.txt)" if not args.dry_run else "")


if __name__ == "__main__":
    main()
