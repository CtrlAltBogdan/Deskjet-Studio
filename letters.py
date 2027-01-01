"""Builds letters.json from letters.txt. The app reads only the JSON."""
import json, re, sys
FIRST = {
 'de': {'f': 'Sehr geehrte Damen und Herren,', 'w': 'Hallo [Name],', 'n': ''},
 'ru': {'f': 'Здравствуйте!', 'w': 'Привет, [имя]!', 'n': ''},
 'en': {'f': 'Dear Sir or Madam,', 'w': 'Dear [name],', 'n': ''},
 'uk': {'f': 'Доброго дня!', 'w': 'Привіт, [ім’я]!', 'n': ''},
}
LAST = {
 'de': {'f': 'Mit freundlichen Grüßen', 'w': 'Herzliche Grüße', 'q': 'In stillem Gedenken', 'n': ''},
 'ru': {'f': 'С уважением,', 'w': 'С теплом,', 'q': 'С глубоким сочувствием,', 'n': ''},
 'en': {'f': 'Yours faithfully,', 'w': 'With best wishes,', 'q': 'With deepest sympathy,', 'n': ''},
 'uk': {'f': 'З повагою,', 'w': 'З теплом,', 'q': 'З глибоким співчуттям,', 'n': ''},
}
GREETINGS = {
 'de': ['Sehr geehrte Damen und Herren,', 'Sehr geehrte Frau [Nachname],', 'Sehr geehrter Herr [Nachname],', 'Guten Tag [Vorname Nachname],', 'Liebe [Name],', 'Lieber [Name],', 'Hallo [Name],'],
 'ru': ['Здравствуйте!', 'Уважаемые дамы и господа!', 'Уважаемая [имя и отчество]!', 'Уважаемый [имя и отчество]!', 'Дорогая [имя]!', 'Дорогой [имя]!', 'Привет, [имя]!'],
 'en': ['Dear Sir or Madam,', 'Dear Ms [surname],', 'Dear Mr [surname],', 'Dear [name],', 'Hello [name],'],
 'uk': ['Доброго дня!', 'Шановні пані та панове!', 'Шановна пані [прізвище]!', 'Шановний пане [прізвище]!', 'Люба [ім’я]!', 'Любий [ім’я]!', 'Привіт, [ім’я]!'],
}
CLOSINGS = {
 'de': ['Mit freundlichen Grüßen', 'Freundliche Grüße', 'Beste Grüße', 'Herzliche Grüße', 'Liebe Grüße', 'In stillem Gedenken'],
 'ru': ['С уважением,', 'С наилучшими пожеланиями,', 'С теплом,', 'Обнимаю,', 'С глубоким сочувствием,'],
 'en': ['Yours faithfully,', 'Yours sincerely,', 'Kind regards,', 'With best wishes,', 'Love,', 'With deepest sympathy,'],
 'uk': ['З повагою,', 'З найкращими побажаннями,', 'З теплом,', 'Обіймаю,', 'З глибоким співчуттям,'],
}
def build():
    kinds = []
    for line in open('letters.txt', encoding='utf-8'):
        line = line.rstrip('\n')
        if not line or line[0] == '#':
            continue
        if line[0] == '@':
            name, icon, group = line[1:].split('|')
            kinds.append(dict(id=name, icon=icon, group=group, title={}, text={}))
            continue
        if line[0] == '!':
            lang, note = line[1:].split('|')
            kinds[-1].setdefault('note', {})[lang] = note
            continue
        lang, title, subject, first, body, last = line.split('|')
        kind = kinds[-1]
        kind['title'][lang] = title
        greeting = FIRST[lang][first]
        body = body.replace('\\n', '\n\n').replace('\n\n–', '\n–')
        # German, Russian and Ukrainian continue in lower case after a comma, English does not.
        if (lang == 'en' or greeting.endswith('!') or not greeting) and body[0].islower():
            body = body[0].upper() + body[1:]
        kind['text'][lang] = dict(s=subject, g=greeting, b=body, c=LAST[lang][last])
    for k in kinds:
        assert set(k['text']) == {'de', 'ru', 'en', 'uk'}, k['id']
        assert len({len(set(re.findall(r'\[[^\]]+\]', json.dumps(v, ensure_ascii=False)))) for v in k['text'].values()}) == 1, (k['id'], 'placeholders differ')
    # Longer keys are not recognised as fields by Letter.blanks.
    assert max(len(m) for m in re.findall(r'\[([^\]\n]+)\]', json.dumps(kinds, ensure_ascii=False)[1:]) if '{' not in m) < 60
    assert all(set(k.get('note', FIRST)) == set(FIRST) for k in kinds)
    assert len({k['id'] for k in kinds}) == len(kinds)
    return dict(groups=['jobcenter', 'contracts', 'office', 'home', 'work', 'family'], greetings=GREETINGS, closings=CLOSINGS, kinds=kinds)
text = json.dumps(build(), ensure_ascii=False, indent=1) + '\n'
if '--check' in sys.argv:
    assert open('letters.json', encoding='utf-8').read() == text, 'run python3 letters.py'
    print('Letters:', len(build()['kinds']), 'samples, 4 languages')
else:
    open('letters.json', 'w', encoding='utf-8').write(text)
