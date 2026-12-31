# Deskjet Studio для HP Deskjet 980cxi

Печать, письма, конверты и обслуживание HP Deskjet 980cxi (C6500A) на Mac с Apple Silicon.

**[Скачать DMG 0.11.0](https://github.com/CtrlAltBogdan/Deskjet-Studio/releases/download/v0.11.0/Deskjet-Studio-0.11.0-arm64.dmg)** · [Все релизы и контрольные суммы](https://github.com/CtrlAltBogdan/Deskjet-Studio/releases)

## Возможности

- Печать PDF, фото и текста с точным предпросмотром листа.
- Письма с подписью и логотипом, конверты DL, C6, C5 и No. 10.
- Правка фото, раскладка на A4, плакаты.
- Состояние принтера, очередь, картриджи HP 45 и HP 78, тестовые листы.
- Инженерный центр: сравнение драйверов, каталог команд, журнал.
- Русский, українська, English, Deutsch.

## Что проверено

| Функция | Состояние |
|---|---|
| Печать через Gutenprint | Работает на принтере |
| Чтение состояния и картриджей | Работает на принтере |
| Автодуплекс через Gutenprint | Не сработал, заблокирован |
| Автодуплекс через HPLIP, чёрный | Работает на принтере |
| Цвет через HPLIP | Проверен на Mac, на бумаге ещё нет |
| Конверты, новые тесты | Проверены на Mac, на бумаге ещё нет |

Приложение не изменяет прошивку принтера и не обходит её отказ от картриджа. Для печати нужны оба картриджа.

## Установка

1. Установите [Gutenprint 5.3.5](https://gimp-print.sourceforge.io/MacOSX.php) и добавьте принтер с очередью `HP_DESKJET_980C`.
2. Откройте DMG и перетащите Deskjet Studio в «Программы».

Нужны macOS 14 или новее и Apple Silicon. Приложение подписано локально и не заверено Apple, поэтому на другом Mac система может спросить подтверждение в «Конфиденциальность и безопасность».

## Документы

- [Руководство пользователя](Docs/GUIDE.md)
- [Почему не работал дуплекс](Docs/DUPLEX.md)
- [Совместимость](Docs/COMPATIBILITY.md)
- [Каталог команд](Docs/COMMANDS.md)
- [Устройство приложения](Docs/ARCHITECTURE.md)
- [Проверки и требования](Docs/TESTS.md)
- [Возврат на 0.10.0](Docs/ROLLBACK.md)

## Сборка

```
bash build.sh     # приложение
bash test.sh      # проверки, принтер не используется
bash package.sh   # DMG и архив исходников
```

Нужны Command Line Tools и Python 3. Homebrew не нужен. Для `test.sh` должен быть установлен Gutenprint с очередью.

## Источники и лицензии

Приложение распространяется по GPL-2.0 или новее. Подробности в [NOTICE.txt](NOTICE.txt).

- [HPLIP 3.26.6](https://sourceforge.net/projects/hplip/files/hplip/3.26.6/): код hpcups и PPD, лицензия HP
- [libusb 1.0.30](https://github.com/libusb/libusb/releases/tag/v1.0.30): LGPL-2.1
- [Gutenprint](https://gimp-print.sourceforge.io/): ставится отдельно
- [Руководство HP для 980cxi](https://h10032.www1.hp.com/ctg/Manual/bpd08643.pdf)
