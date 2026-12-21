# GROK — СРОЧНО РАЗОБРАТЬ И ДОБИТЬ АВТОПОЛУЧЕНИЕ ТОКЕНА ARIZONA MOBILE

Ты — senior reverse engineer Android, NeoMloader, LuaJIT, RakLua/RakNet и CEF. Не ограничивайся советами: изучи ВСЕ файлы ZIP, найди реальную причину, подготовь конкретный патч и тесты.

## Цель
В Arizona Mobile 17.9.8 (1798), Android arm64-v8a, NeoMloader 1.0.85 build 185 автоматически получить игровой API token из легитимного события авторизации игры `event.api.setToken`, сохранить локально и использовать в ArzMarket 3.57 API. Premium key Marketplace — отдельный ключ, он уже проверен. Пользователь не должен вводить игровой токен вручную.

## Самые важные факты с устройства
Последняя диагностика клиента 0.1.30:
- RakLua: загружен.
- RakLua BitStream API доступен.
- onReceivePacket hook: установлен.
- Пакетов 220: 478 (в последующем логе 486).
- Последний subID: 159.
- setToken events: 0.
- Ошибок чтения: 0.
- Наблюдаемые счётчики subID: 0=26, 10=1, 102=1, 105=1, 108=14, 120=3, 121=1, 122=1, 127=46, 155=50, 157=152, 159=32, 161=4, ... (смотри приложенный device evidence).
- Нужный subID 17 не был найден.
- Новый диагностический клиент 0.1.31 дополнительно проверяет subID на byte offset 0 и после пропуска 8 бит. Его CI прошёл, но на устройстве ещё не проверялся.
- Это означает: модуль и callback работают, но нужное событие не обнаружено. Не заявляй, что токен получен.

## Исходные доказательства
В ZIP есть оригинальный `cache (2).zip`, исходный LuaJIT bytecode ArzMarket 3.57 и workflow, который извлекает и декомпилирует его. В HANDOFF.md и PORT_AUDIT.md есть ранее установленные факты о структуре:
- PC MoonLoader использует packet 220, пропускает внешний 8-bit packet ID, затем читает sub-ID 17.
- subID 17 содержит server ID, uint16 длину, encoded flag и CEF строку.
- CEF строка содержит вызов `event.api.setToken` с JSON `token` и `server`.
- Это PC-поведение НЕ доказывает, что Android Arizona Mobile передаёт событие так же.
- Android лог показывает много packet 220, но не subID17. Наблюдаемые прочие subID считать неизвестными, если нет первичного доказательства.

## Обязательный аудит — не угадывай API
1. Самостоятельно изучи оригинальный ZIP и LuaJIT bytecode. Запусти приложенный decompile workflow или используй совместимый LuaJIT decompiler/disassembler. Извлеки только необходимые доказательства: регистрацию event handler, разбор packet 220/subID17, CEF event, извлечение token/server и API request. Не публикуй декомпилированный проприетарный исходник.
2. Изучи фактический Android NeoMloader API из его исходников/документации. Установи точные сигнатуры RakLua, samp.events, RPC hooks, CEF/WebView/Java bridge и других script-facing callbacks. Не используй desktop MoonLoader или MonetLoader предположения.
3. Проверь все возможные каналы доставки: packet 220, другие packet ID, RPC, CEF/WebView JS bridge, Android native/Java callback, game event dispatcher. Выясни, может ли событие вообще быть доступно Lua на Android.
4. Разбери почему Android видит packet 220 subID 159 и другие значения, но не 17. Это может быть другая упаковка/смещение/тип потока/кодировка, другой event ID, отсутствие события на Android или неправильная точка hook. Докажи вариант, не угадывай.
5. Проверь RakLua callback signature, packet ID и BitStream ownership, позицию чтения, bit alignment, string encoding/compression, границы/fragmentation. Восстанавливай cursor во всех ветках. Не сканируй бесконтрольно произвольные строки из BitStream.
6. Проверь текущий release/ArzMarket_Neo.lua, updater, manifest и тесты. В репозитории могли остаться несогласованные версии/хэши/размеры. Пересчитай размер UTF-8 bytes и SHA256 из точных файлов одного commit. Исправь.
7. Подготовь минимальный безопасный диагностический patch, который выдаёт только metadata и boolean marker hits — НИКАКИХ токенов, сырых CEF строк, полных payload, premium keys, cookies или auth JSON.
8. Добавь LuaJIT tests для всех форматов и offset/cursor/error cases. CI mock test не выдавай за проверку реального устройства.
9. Дай ясный вывод: найден ли реальный Android callback/token path? Если нет — какой ровно один следующий тест нужен и почему.

## Ограничения безопасности
- Не запрашивай у пользователя token, premium key, UserTempKey, cookies, ArzMarketAuth.json или ArzMarketPremium.json.
- Не отправляй секреты на внешние сервера/логи/аналитику.
- Не отключай TLS и не подменяй HTTPS.
- Не используй бесконечные/тяжёлые сканы на игровом потоке.
- Не выдумывай функции NeoMloader.
- Сохрани оригинальный cache (2).zip, не перезаписывай его.
- Не делай вид, что авторизация работает без доказанного реального Android теста.

## Результат
Верни:
A) точную причину setTokenEvents=0 с доказательствами и ссылками на файлы/строки;
B) правильный Android capture implementation или доказательство, что путь недоступен скрипту;
C) patch/diff, unit tests, manifest SHA/size, CI;
D) один простой тест пользователю с конкретным ожидаемым результатом.
Работай от приложенного snapshot и оригинального архива, а не только по этому тексту.

<!-- Bundle packaging trigger; prompt content unchanged. -->
