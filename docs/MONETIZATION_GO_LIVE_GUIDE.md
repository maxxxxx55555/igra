# Last Streetlight · запуск монетизации за 5 минут

Пять минут — на действия в консоли при готовых аккаунтах. Проверки Google, сборка и тестирование занимают дополнительное время. Запустите `tools\release\Launch-OwnerConsole.bat` и выберите RU.

## 1. Настройте выплаты в двух сервисах

- В [Google Play Console](https://play.google.com/console/) откройте настройки платежей. Создайте или привяжите платёжный профиль продавца для покупок через Google Play Billing 8.3.0.
- В [AdMob](https://apps.admob.com/v2/payments) откройте «Платежи» → «Платёжные данные». Проверьте профиль для рекламных выплат отдельно.
- В каждом профиле подтвердите личность и налоговые данные по запросу. Когда станет доступна кнопка добавления способа выплат, укажите банковский счёт или карту, если она доступна для выплат в вашей стране. Подтвердите реквизиты и выберите основной способ.

## 2. Активируйте товары и рекламу

В Play Console выберите `com.maxsimkasky.laststreetlight` → «Монетизация» → «Разовые товары». Если раздел требует сборку с разрешением Billing, сначала загрузите AAB из шага 3 во внутренний трек. Создайте четыре товара, заполните названия и описания на русском и английском, проверьте цены по странам и активируйте варианты покупки.

| ID | Что получает игрок | Цена в США |
|---|---|---|
| `tls_supporter_lantern` | Однократно — знак покровителя, отключение предложений рекламы и 500 монет | $2.99 |
| `tls_remove_ad_prompts` | Однократно — отключение предложений рекламы | $1.99 |
| `tls_supply_drop_small` | Повторная покупка — 400 монет | $0.99 |
| `tls_supply_drop_large` | Повторная покупка — 1200 монет | $2.49 |

1. Добавьте в AdMob приложение Android с тем же именем пакета и создайте блок «Реклама с вознаграждением».
2. В консоли владельца (`OwnerReleaseConsole.py`) на вкладке «Запуск» вставьте рабочий **App ID** со знаком `~` и **Rewarded Ad Unit ID** со знаком `/`. Нажмите «Сохранить рабочие ID и пересобрать шаблон Gradle». Дождитесь успешной сборки шаблона.
3. Нажмите «Копировать app-ads.txt». Добавьте строку в корень сайта разработчика по адресу `https://ваш-домен/app-ads.txt`. Укажите сайт в карточке Google Play, откройте файл без авторизации и запросите проверку в AdMob.

## 3. Соберите и проверьте релиз

1. На машине с настроенным экспортом Android укажите путь к bundletool в `BUNDLETOOL_JAR`. На вкладке «Ключ и выпуск» заполните Keystore, Key alias и Store password для ключа загрузки. Для веб-версии задайте переменные `GODOT_ANDROID_KEYSTORE_RELEASE_PATH`, `GODOT_ANDROID_KEYSTORE_RELEASE_USER` и `GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD` перед запуском.
2. На вкладке «Запуск» нажмите **«Собрать и проверить подписанный AAB»**. После сообщения `signature verified` загрузите `build/tls.aab` в Play Console → Internal testing → Create new release. Добавьте тестировщиков и отправьте им ссылку на установку.
3. Добавьте аккаунты для тестирования лицензий и зарегистрируйте тестовое устройство в AdMob. Проверьте выдачу каждой покупки, повторную покупку монет, восстановление постоянных бонусов и награду за тестовую рекламу. Если награда пропала или начислилась дважды, остановите выпуск.
4. Проверьте политику конфиденциальности, раздел «Безопасность данных», декларацию рекламы и возрастной рейтинг. После выполнения требований Google к тестированию выберите проверенный выпуск → Promote release → Production. Проверьте страны и отправьте выпуск на рассмотрение.

### Internal track checks

- Use a license tester and an AdMob test device. Confirm the four product IDs and their grants against the console table. Keep multi-quantity purchases off. The bridge accepts one unit per transaction.
- Cancel one purchase and leave another pending. Neither should change the balance. Complete the pending payment, restart twice and check that the balance increases exactly once. Restore permanent perks and check that the 500-coin bonus does not repeat on the same profile.
- Disconnect before starting the game. Check the saved balance and map supplies after a normal suspend and resume. Reconnect, change consent where available, then dismiss a test ad early. Only a completed reward should credit coins. Check prompt removal with both permanent products.
- Rebuild the template after changing either Java bridge or the AdMob app ID. Confirm Billing 8.3.0 and the four permissions in the final manifest. Keep test devices registered until testing ends.

### Материалы для карточки

В `C:\Users\Maxsim\Desktop\TLS_v2_release_out` положите парные игровые кадры в `screenshots_ru` и `screenshots_en` в одинаковом порядке (`01.png`, `02.png` и далее). В `store_art_final` поместите `play_icon_master.jpg` и `feature_graphic_master.jpg`. Установите Pillow и добавьте ffmpeg в PATH для роликов. Нажмите **Build-PlayStoreMarketingKitV2.ps1** в консоли и проверьте язык интерфейса на каждом кадре в `marketing_kit_v2`.
