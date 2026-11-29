import Foundation

/// Interface strings in Russian, Ukrainian and English (like the mobile app),
/// picked from the system language.
enum L {
    private static let lang: Int = {
        let code = Locale.preferredLanguages.first?.prefix(2) ?? "en"
        return code == "ru" ? 0 : code == "uk" ? 1 : 2
    }()

    private static func t(_ ru: String, _ uk: String, _ en: String) -> String {
        [ru, uk, en][lang]
    }

    static var home: String { t("Мой дом", "Мій дім", "My home") }
    static var online: String { t("онлайн", "онлайн", "online") }
    static var offline: String { t("офлайн", "офлайн", "offline") }
    static var connecting: String { t("подключение", "підключення", "connecting") }
    static var unauthorized: String { t("токен отклонён", "токен відхилено", "token rejected") }
    static var notConfigured: String {
        t("Укажите адрес Home Assistant и токен в настройках.",
          "Вкажіть адресу Home Assistant і токен у налаштуваннях.",
          "Enter your Home Assistant address and token in Settings.")
    }
    static var openSettings: String { t("Открыть настройки", "Відкрити налаштування", "Open Settings") }

    static var sun: String { t("солнце", "сонце", "sun") }
    static var house: String { t("дом", "дім", "home") }
    static var battery: String { t("батарея", "батарея", "battery") }
    static var charging: String { t("заряд", "заряд", "charging") }
    static var discharging: String { t("разряд", "розряд", "discharging") }
    static var idle: String { t("покой", "спокій", "idle") }
    static var grid: String { t("сеть", "мережа", "grid") }
    static var fromGrid: String { t("из сети", "з мережі", "from grid") }
    static var toGrid: String { t("в сеть", "в мережу", "to grid") }
    static var micro: String { t("микроинвертор", "мікроінвертор", "microinverter") }
    static var generator: String { t("генератор", "генератор", "generator") }
    static var smartLoad: String { t("smart load", "smart load", "smart load") }
    static var ev: String { t("авто", "авто", "EV") }
    static var inverter: String { t("инвертор", "інвертор", "inverter") }
    static var temperature: String { t("температура", "температура", "temperature") }

    static var today: String { t("СЕГОДНЯ", "СЬОГОДНІ", "TODAY") }
    static var generation: String { t("генерация", "генерація", "generation") }
    static var consumption: String { t("потребл.", "спожив.", "consumed") }
    static var imported: String { t("импорт", "імпорт", "import") }
    static var exported: String { t("экспорт", "експорт", "export") }
    static var kwhNote: String { t("все значения в кВт·ч", "усі значення в кВт·год", "all values in kWh") }
    static func sunsetIn(_ s: String) -> String { t("До заката \(s)", "До заходу \(s)", "Sunset in \(s)") }
    static func sunriseAt(_ s: String) -> String { t("Восход в \(s)", "Схід о \(s)", "Sunrise at \(s)") }
    static func forecastLeft(_ s: String) -> String {
        t("прогноз ещё ~\(s) \(kWh)", "прогноз ще ~\(s) \(kWh)", "forecast ~\(s) \(kWh) more")
    }

    static var kW: String { t("кВт", "кВт", "kW") }
    static var W: String { t("Вт", "Вт", "W") }
    static var kWh: String { t("кВт·ч", "кВт·год", "kWh") }

    static var settings: String { t("Настройки…", "Налаштування…", "Settings…") }
    static var settingsTitle: String { t("HA Energy Bar — настройки", "HA Energy Bar — налаштування", "HA Energy Bar Settings") }
    static var quit: String { t("Выйти", "Вийти", "Quit") }
    static var refresh: String { t("Обновить", "Оновити", "Refresh") }

    // Settings
    static var connection: String { t("Подключение", "Підключення", "Connection") }
    static var serverURL: String { t("Адрес Home Assistant", "Адреса Home Assistant", "Home Assistant URL") }
    static var token: String { t("Долгосрочный токен", "Довгостроковий токен", "Long-lived access token") }
    static var tokenHint: String {
        t("Профиль → Безопасность → Долгосрочные токены доступа",
          "Профіль → Безпека → Довгострокові токени доступу",
          "Profile → Security → Long-lived access tokens")
    }
    static var cloudflare: String { t("Cloudflare Access (необязательно)", "Cloudflare Access (необов'язково)", "Cloudflare Access (optional)") }
    static var saveConnect: String { t("Сохранить и подключиться", "Зберегти і підключитися", "Save & Connect") }
    static var menuBar: String { t("Строка меню", "Рядок меню", "Menu bar") }
    static var showIcons: String { t("Иконки", "Іконки", "Show icons") }
    static var units: String { t("Единицы мощности", "Одиниці потужності", "Power units") }
    static var color: String { t("Цвет", "Колір", "Color") }
    static var launchAtLogin: String { t("Запускать при входе", "Запускати під час входу", "Launch at login") }
    static var sensors: String { t("Сенсоры", "Сенсори", "Sensors") }
    static var sensorsHint: String {
        t("Пусто — автоопределение. Найденный сенсор показан серым.",
          "Порожньо — автовизначення. Знайдений сенсор показано сірим.",
          "Empty = auto-detect. The detected sensor is shown in grey.")
    }
    static var signs: String { t("Знаки", "Знаки", "Signs") }
    static var gridSign: String { t("Сеть: «+» это", "Мережа: «+» це", "Grid: “+” means") }
    static var batterySign: String { t("Батарея: «+» это", "Батарея: «+» це", "Battery: “+” means") }
    static var auto: String { t("авто", "авто", "auto") }
    static var importWord: String { t("импорт", "імпорт", "import") }
    static var exportWord: String { t("экспорт", "експорт", "export") }
    static var chargeWord: String { t("заряд", "заряд", "charge") }
    static var dischargeWord: String { t("разряд", "розряд", "discharge") }

    static func item(_ m: MenuItem) -> String {
        switch m {
        case .pv: t("Солнце", "Сонце", "Solar")
        case .pvTotal: t("Солнце + микроинвертор", "Сонце + мікроінвертор", "Solar + microinverter")
        case .load: t("Дом", "Дім", "Home load")
        case .battery: t("Батарея %", "Батарея %", "Battery %")
        case .batteryPower: t("Батарея кВт", "Батарея кВт", "Battery power")
        case .grid: t("Сеть", "Мережа", "Grid")
        case .gen: t("Микроинвертор / GEN", "Мікроінвертор / GEN", "Microinverter / GEN")
        case .car: t("Авто", "Авто", "EV charger")
        case .temp: t("Темп. инвертора", "Темп. інвертора", "Inverter temp")
        }
    }

    static func phosphor(_ p: Phosphor) -> String {
        switch p {
        case .green: t("зелёный", "зелений", "green")
        case .amber: t("янтарный", "бурштиновий", "amber")
        case .ice: t("холодный белый", "холодний білий", "ice")
        }
    }
}
