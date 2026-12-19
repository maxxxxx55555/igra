# Last Streetlight · Android 2.0.0 release runbook

## v2.0.0 phone testing and Play release

Offline single-player supports RU and EN. All 11 districts, their distinct interiors and setpieces, 11 monster species with warning cues and five endings remain available without purchases or ads. Before monetization testing, check pitch-dark lighting, the starry moonlit sky, translucent wet puddles, 88 interactive physics props and weapon and flashlight VFX against the [release checklist](../RELEASE_CHECKLIST.md).

On Windows install JDK 17, point `JAVA_HOME` at the JDK and add `%JAVA_HOME%\bin` to Path. Set `ANDROID_HOME` to the SDK directory, normally `%LOCALAPPDATA%\Android\Sdk`. Install Platform 36, Build Tools and Platform Tools. Match these paths in Godot and reopen the console.

For a local phone, configure Godot and the original template as in step 4. Select demo mode, apply both demo IDs from the table and rebuild. Choose **Build local demo APK**. Install with `adb install -r build/phone-test.apk`. This debug export uses `test_mode=true` and needs no upload key. Test consent, cancellation and single reward delivery. Never sign this APK for distribution.

For Play, work in a private release copy. Follow the steps below. Keep the upload key outside the project. Verify the new AAB with both artifact checks in the checklist. A stale template, demo publisher `3940256099942544` anywhere in the AAB, or merged AD_ID permission blocks release. Keep the shared checkout in demo mode.

## Owner checklist

1. In [Play Console](https://play.google.com/console/), open **Settings → Payments profile** and create or link the merchant profile for the developer account. Complete identity and tax checks. Under **How you get paid → Add payment method**, enter the eligible payout account, save it, complete the verification requested by Google and set it as primary. Use a card only if Google explicitly lists it as a payout option in the merchant country. A card saved for paying Google does not receive developer proceeds. If only bank transfer is offered, provide the requested bank details. Resolve any payout holds.
2. Open **AdMob → Payments → Payments info** separately. Select the correct payments account and add and verify its payout method when eligible. Keep financial details and signing credentials out of the repository.
3. In AdMob, add the Android app `com.maxsimkasky.laststreetlight`, link the matching Play listing when available and create a **Rewarded** unit. Configure and publish applicable consent messages under **Privacy & messaging**. Register test devices before requesting ads with production IDs.
4. On the release machine set `GODOT_BIN` to Godot 4.7 stable, `GODOT_ANDROID_SOURCE` to its original `android_source.zip` and `BUNDLETOOL_JAR` to the bundletool JAR. Configure the Android SDK and JDK for Godot. From the repository root run `python3 tools/release/OwnerReleaseConsole.py` or use `tools\release\Launch-OwnerConsole.bat`. Choose English in the desktop console.
5. On **Launch monetization**, replace both demo values below with IDs from the same publisher account. Choose **Save live IDs and rebuild Gradle template**. Wait for success and verify both replacements and `"test_mode": false` in `data/config/ads_config.json`. If the rebuild fails, stop and recheck the original template path. Use **Copy app-ads.txt snippet**, verify the publisher ID against AdMob and publish the line at `/app-ads.txt` on the developer website listed in Play. Request AdMob verification.
6. In **Keystore & Release**, supply the upload keystore, alias and store password. Return to **Launch monetization → Build and verify signed AAB**. Require `signature verified`, package match, versionCode 21, minSdk 29, targetSdk 36, Billing 8.3.0, the live App ID and the four expected permissions listed in [the listing](../store/listing.md). Upload only the newly verified `build/tls.aab` to **Testing → Internal testing → Create new release**. Confirm the upload certificate matches Play App Signing and that the version code is unused.
7. Activate the four one-time products below with regional prices and single-quantity purchase options. Run the internal checks before promotion. Reconcile Data safety, ads, target audience and content rating with [the form answers](../store/IARC_ANSWERS.md). Verify both languages of the public policy from a signed-out browser. Promote the tested release only after all checks and Play testing requirements pass.

| Configuration field | Demo value to replace | AdMob source |
|---|---|---|
| `android_app_id` | `ca-app-pub-3940256099942544~3347511713` | Apps → App settings → App ID |
| `android_rewarded_unit_id` | `ca-app-pub-3940256099942544/5224354917` | Apps → Ad units → Rewarded → Ad unit ID |

## Инструкция для владельца

Запустите `tools\release\Launch-OwnerConsole.bat` и выберите RU. Пути к Godot, исходному шаблону и bundletool задайте до запуска, как указано в шаге 4 выше.

## 1. Настройте выплаты в двух сервисах

- В [Google Play Console](https://play.google.com/console/) откройте настройки платежей. Создайте или привяжите платёжный профиль продавца для покупок через Google Play Billing 8.3.0.
- В [AdMob](https://apps.admob.com/v2/payments) откройте «Платежи» → «Платёжные данные». Проверьте профиль для рекламных выплат отдельно.
- В каждом профиле подтвердите личность и налоговые данные по запросу. Когда станет доступна кнопка добавления способа выплат, укажите банковский счёт. Карту можно указать, только если Google предлагает перечислять на неё выплаты в вашей стране. Карта для оплаты сервисов Google сама по себе для получения выплат не подходит. Подтвердите реквизиты и выберите основной способ.

## 2. Активируйте товары и рекламу

В Play Console выберите `com.maxsimkasky.laststreetlight` → «Монетизация» → «Разовые товары». Если раздел требует сборку с разрешением Billing, сначала загрузите AAB из шага 3 во внутренний трек. Создайте четыре товара, заполните названия и описания на русском и английском, проверьте цены по странам и активируйте варианты покупки.

| ID | Что получает игрок | Резервная цена (USD) |
|---|---|---|
| `tls_supporter_lantern` | Однократно — золотой луч, знак покровителя, отключение предложений рекламы и 500 монет | $2.99 |
| `tls_remove_ad_prompts` | Однократно — отключение предложений рекламы | $1.99 |
| `tls_supply_drop_small` | Повторная покупка — 400 монет | $0.99 |
| `tls_supply_drop_large` | Повторная покупка — 1200 монет | $2.49 |

1. Добавьте в AdMob приложение Android с тем же именем пакета и создайте блок «Реклама с вознаграждением».
2. В консоли владельца (`OwnerReleaseConsole.py`) на вкладке «Запуск» вставьте рабочий **App ID** со знаком `~` и **Rewarded Ad Unit ID** со знаком `/`. Нажмите «Сохранить рабочие ID и пересобрать шаблон Gradle». Дождитесь успешной сборки шаблона. Сверьте оба ID в `data/config/ads_config.json` и убедитесь, что `test_mode` равен `false`.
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
