"""Writes Docs/COMMANDS.md from capabilities.json. With --check only compares."""
import json,sys
S={'verified':'проверено на этом принтере','ready':'готово к проверке','source':'есть в исходниках','refused':'получен отказ','nodata':'нет данных','unsupported':'не поддерживается'}
D={'in':'чтение','out':'запись','in/out':'чтение и запись','mechanical':'действие рукой','press':'кнопка принтера','look':'осмотр'}
C={'none':'нет','none; an active job restarts from page 1':'нет; активное задание начнётся с первой страницы','most ink of both pens':'больше всего чернил обоих картриджей','more ink of both pens':'больше чернил обоих картриджей','ink of both pens':'чернила обоих картриджей','paper, black ink':'бумага, чёрные чернила','photo paper, ink':'фотобумага, чернила','1 envelope':'1 конверт','1 sheet':'1 лист','1 sheet, ink':'1 лист, чернила','paper, colour ink':'бумага, цветные чернила','paper, ink':'бумага, чернила'}
def cell(x):
    if isinstance(x,dict):x=x.get('ru') or x.get('en')
    return str(x if x not in (None,'') else '—').replace('|','\\|').replace('\n',' ')
items=json.load(open('capabilities.json',encoding='utf-8'))['items']
o=['# Каталог команд и возможностей','','Файл создан из [capabilities.json](../capabilities.json) командой `python3 Tests/commands.py`. Тот же каталог открыт в приложении: «Инженерный центр» → «Возможности».','',
'Статус «проверено» относится к одному экземпляру HP Deskjet 980cxi (C6500A). «Готово к проверке» значит, что функция собрана и проверена на Mac, но не подтверждена на бумаге или ответом принтера.','','| Возможность | Статус | Дата |','|---|---|---|']
o+=[f"| [{cell(x['title'])}](#{x['id']}) | {S[x['status']]} | {x['date']} |" for x in items]
for x in items:
    o+=['',f'<a id="{x["id"]}"></a>','',f"## {cell(x['title'])}",'',cell(x['purpose']),'']
    rows=[('Статус',S[x['status']]+', '+x['date']),('Канал',x['transport']),('Направление',D.get(x['direction'],x['direction'])),('Модель',x['scope']),('Условия',x['conditions']),('Расход',C.get(x['consumes'],x['consumes'])),('Ответ',C.get(x['reply'],x['reply'])),('Тайм-аут',x['timeout']),('Остановка',x['stop']),('Заметка',x['note'])]
    o+=['| | |','|---|---|']+[f'| {a} | {cell(b)} |' for a,b in rows]
    o+=[f"| Источник | [{cell(s['name'])}]({s['url']}), {cell(s['ref'])} |" for s in x['sources']]
text='\n'.join(o)+'\n'
if '--check' in sys.argv:
    assert open('Docs/COMMANDS.md',encoding='utf-8').read()==text,'run python3 Tests/commands.py'
    print('Docs/COMMANDS.md matches capabilities.json')
else:open('Docs/COMMANDS.md','w',encoding='utf-8').write(text)
