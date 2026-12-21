# ЗАДАЧА ДЛЯ GROK: ДОБИТЬ АВТОПОЛУЧЕНИЕ ТОКЕНА ARIZONA MOBILE

Изучи весь приложенный ZIP, особенно оригинальный `original/cache (2).zip`, `docs/HANDOFF.md`, `docs/PORT_AUDIT.md`, текущий NeoMloader-клиент, updater, manifest, тесты и device log.

**Цель:** добиться автоматического получения игрового API token из Arizona Mobile 17.9.8 (1798, arm64-v8a) через NeoMloader 1.0.85 build 185. Не путай его с уже проверенным ArzMarket premium key. Пользователь не должен вводить игровой токен вручную.

**Что реально происходит на устройстве (клиент 0.1.30):**
- RakLua загружен, BitStream API доступен, onReceivePacket hook установлен.
- Видно 478–487 пакетов 220.
- Последний subID 159; счётчики содержат 0,10,102,105,108,120,121,122,127,155,157,159,161 и др.
- setTokenEvents=0, ошибок чтения=0. subID 17 не обнаружен.
- Клиент 0.1.31 добавил проверку subID на byte offset 0 и после 8 бит; CI прошёл, но на устройстве ещё не проверялся.

**Сделай настоящее расследование, не очередную догадку:**
1. Исследуй оригинальный архив и LuaJIT bytecode; проверь/запусти decompile workflow. Выведи доказательства оригинального PC-пути `event.api.setToken`, но не публикуй проприетарный декомпилят.
2. Найди фактические Android NeoMloader/RakLua/CEF API и точные сигнатуры. Не предполагай desktop MoonLoader или MonetLoader.
3. Проверь все реальные каналы: packet 220 и другие packet IDs, RPC, CEF/WebView/Java/native bridge и Lua event dispatcher. Объясни, почему Android не видит subID17.
4. Проверь BitStream framing, смещение, cursor, encoding/compression, callback timing и владение потоком. Не сканируй бесконтрольно payload.
5. Исправь код только на основании доказательств. Добавь LuaJIT-тесты, корректное восстановление cursor и согласованные version/size/SHA256 в manifest. Проверь CI на одном commit.
6. Дай точный вывод: найден ли рабочий Android-путь? Если нет — какой один минимальный тест/факт ещё необходим.

**Безопасность:** никогда не запрашивай и не логируй сам token, premium key, cookies, UserTempKey, ArzMarketAuth.json/ArzMarketPremium.json или сырые payload. Не отправляй секреты наружу, не отключай TLS, не выдумывай API и не утверждай, что токен получен по одному лишь mock-тесту.

**Результат:** причина setTokenEvents=0 с доказательствами; конкретный patch/diff; тесты и CI; один простой следующий тест на телефоне. Работай с приложенными файлами и оригинальным архивом, сохрани архив без изменений.
