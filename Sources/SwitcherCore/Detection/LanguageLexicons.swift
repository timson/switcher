import Foundation

/// Compact offline high-frequency lexicons for English, Russian, and Hebrew,
/// plus a technical/developer whitelist to prevent false positives on code tokens and acronyms.
public enum LanguageLexicons {
    /// Technical commands, DevOps tools, acronyms, and slang that should remain English and never trigger auto-switching.
    public static let englishTechnicalWhitelist: Set<String> = [
        // Core dev, web & protocols
        "git", "ssh", "scp", "ftp", "sftp", "http", "https", "url", "uri", "api", "sdk", "cli", "gui", "ide",
        "json", "yaml", "yml", "xml", "html", "css", "scss", "sql", "csv", "svg", "png", "jpg", "jpeg", "webp",
        "pdf", "zip", "tar", "gz", "dmg", "pkg", "app", "exe", "bin", "src", "lib", "dev", "prod", "stg", "env",
        "npm", "npx", "yarn", "pnpm", "bun", "deno", "pip", "uv", "poetry", "brew", "apt", "dnf", "yum", "apk",
        "sudo", "grep", "rg", "fd", "fzf", "awk", "sed", "jq", "yq", "curl", "wget", "vim", "nvim", "nano",
        "zsh", "bash", "fish", "tmux", "screen", "gpg", "tls", "ssl", "tcp", "udp", "dns", "vpn", "mtu", "bgp",
        "jwt", "oauth", "oidc", "saml", "uuid", "ulid", "utf", "ascii", "regex", "cron", "grpc", "rest", "graphql", "wasm",
        "cpu", "gpu", "npu", "ram", "ssd", "nvme", "hdd", "usb", "arm64", "mac", "macos", "ios", "ipad", "xcode", "swift",
        "rust", "rustc", "cargo", "golang", "python", "pytest", "node", "react", "vue", "svelte", "vite", "esbuild",
        // DevOps, containers, cloud & SRE
        "docker", "podman", "k8s", "k3s", "k9s", "kubectl", "helm", "minikube", "kind", "argo", "argocd", "flux",
        "istio", "cilium", "envoy", "nginx", "caddy", "haproxy", "traefik", "terraform", "tofu", "pulumi", "ansible",
        "vagrant", "packer", "vault", "consul", "nomad", "prometheus", "grafana", "loki", "tempo", "jaeger", "otel",
        "kafka", "nats", "rabbitmq", "redis", "memcached", "psql", "postgres", "mysql", "sqlite", "mongosh", "etcd",
        "aws", "gcp", "azure", "eks", "ecs", "ec2", "rds", "iam", "vpc", "alb", "nlb", "cdn", "waf", "kms", "sqs", "sns", "s3",
        "systemctl", "journalctl", "iptables", "nftables", "netstat", "lsof", "tcpdump", "dig", "nslookup", "mtr",
        "openssl", "certbot", "rsync", "chmod", "chown", "chgrp", "xargs", "htop", "btop", "bat", "tldr",
        "ls", "cd", "pwd", "cat", "rm", "mv", "cp", "mkdir", "rmdir", "touch", "ps", "pkill", "pgrep", "df", "du",
        "gh", "glab", "mvn", "gradle", "cmake", "ninja", "bazel", "mise", "asdf", "nix", "nixos",
        // AI / CLI agents / workflows / infrastructure / chat abbreviations
        "llm", "gpt", "mcp", "rag", "ml", "ai", "gemini", "codex", "claude", "aider", "copilot", "agy",
        "ollama", "vllm", "qwen", "openvino", "onnx", "gguf", "lora",
        "subagent", "subagents", "worktree", "worktrees", "orchestrator", "herdr",
        "proxmox", "mikrotik", "wireguard", "tailscale", "portainer", "nodered", "flipper", "zfs",
        "ui", "ux", "qa", "ci", "cd", "pr", "mr", "wip", "rfc", "adr", "sre", "sla", "slo",
        "todo", "fixme", "bug", "feat", "docs", "test", "spec", "lint", "fmt", "diff", "log", "tmp", "var", "etc", "opt",
        "ok", "okay", "lol", "omg", "btw", "fyi", "asap", "tbd", "eta", "idk", "imo", "imho", "tbh",
        "thx", "ty", "pls", "plz", "brb", "afk", "lgtm", "ack", "nack", "ping", "pong", "sync", "async"
    ]

    /// High-frequency English words (lowercase).
    public static let englishWords: Set<String> = Set(englishWordList.split(whereSeparator: \.isWhitespace).map(String.init))

    /// High-frequency Russian words (lowercase Cyrillic).
    public static let russianWords: Set<String> = Set(russianWordList.split(whereSeparator: \.isWhitespace).map(String.init))

    /// High-frequency Modern Hebrew words (unvocalized).
    public static let hebrewWords: Set<String> = Set(hebrewWordList.split(whereSeparator: \.isWhitespace).map(String.init))

    /// Common brand & product names (lowercased for matching) protected from false switching
    /// and recognized even when accidentally typed in Russian/Hebrew layout (e.g., `ПшеРги` -> `GitHub`).
    public static let brandWords: Set<String> = [
        "apple", "iphone", "ipad", "ipod", "macbook", "imac", "airpods", "airdrop", "icloud", "xcode", "swiftui",
        "google", "gmail", "chrome", "chromium", "android", "youtube", "firebase", "bigquery", "colab",
        "github", "gitlab", "bitbucket", "chatgpt", "openai", "anthropic", "claude", "gemini", "codex", "deepseek",
        "mistral", "perplexity", "copilot", "cursor", "windsurf", "antigravity", "replit",
        "microsoft", "windows", "azure", "vscode", "teams", "outlook", "onedrive", "linkedin", "skype",
        "amazon", "netflix", "spotify", "telegram", "whatsapp", "signal", "viber", "discord", "slack", "zoom",
        "notion", "linear", "figma", "miro", "jira", "confluence", "trello", "asana", "obsidian", "raycast", "alfred",
        "docker", "kubernetes", "terraform", "ansible", "jenkins", "circleci", "datadog", "sentry", "grafana",
        "prometheus", "cloudflare", "vercel", "netlify", "supabase", "heroku", "digitalocean", "hetzner", "linode",
        "stripe", "paypal", "shopify", "twilio", "sendgrid", "algolia", "elastic", "mongodb", "postgres", "postgresql",
        "redis", "kafka", "rabbitmq", "nginx", "apache", "homebrew", "sketchybar", "hammerspoon", "karabiner",
        "iterm", "ghostty", "wezterm", "alacritty", "neovim", "jetbrains", "intellij", "pycharm", "webstorm", "goland",
        "yandex", "habr", "ozon", "wildberries", "tinkoff", "sber", "avito", "vkontakte"
    ]

    public static func contains(_ word: String, in language: SupportedLanguage) -> Bool {
        let lower = word.lowercased()
        switch language {
        case .english:
            return englishWords.contains(lower) || englishTechnicalWhitelist.contains(lower) || brandWords.contains(lower)
        case .russian:
            return russianWords.contains(lower)
        case .hebrew:
            return hebrewWords.contains(lower)
        case .ukrainian:
            return ukrainianWords.contains(lower)
        case .arabic, .german, .french, .spanish, .polish:
            // Delegated to macOS 100K+ NSSpellChecker & Apple NaturalLanguage oracle.
            return false
        }
    }

    private static let russianSingleLetterWords: Set<String> = ["в", "и", "с", "к", "у", "о", "а", "я"]
    private static let ukrainianSingleLetterWords: Set<String> = ["в", "у", "і", "й", "з", "о", "а", "я"]

    /// True if a 1–2 character token is a legitimate standalone word in `language`
    /// (used for two-word retroactive healing such as `yt hf,jnftn` -> `не работает`, `d rjycjkb` -> `в консоли`).
    public static func isStandaloneShortWord(_ lower: String, in language: SupportedLanguage) -> Bool {
        let cleaned = lower.lowercased()
        switch cleaned.count {
        case 1:
            switch language {
            case .english:
                return cleaned == "a" || cleaned == "i"
            case .russian:
                return russianSingleLetterWords.contains(cleaned)
            case .ukrainian:
                return ukrainianSingleLetterWords.contains(cleaned)
            default:
                return false
            }
        case 2:
            return contains(cleaned, in: language)
        default:
            return false
        }
    }

    /// High-frequency Ukrainian words (distinguished from Russian by і/ї/є/ґ & core vocabulary).
    public static let ukrainianWords: Set<String> = Set("""
    привіт вітаю дякую будь ласка добре так ні що це як коли чому де хто можна потрібно зараз
    сьогодні завтра вчора робота час людина люди дім день рік тиждень місяць також тільки дуже
    просто потім якщо або але для мене тебе нього тут там вже ще все так ось куди звідки бувай
    доброго ранку вечора ночі справа справи чудово гаразд зрозуміло звісно напевно здається думаю
    знаю хочу можу треба має варто давайте давай скажи розкажи покажи допоможи почекай хвилинку
    повідомлення лист пошта дзвінок телефон комп'ютер сервер дані система оновлення помилка проблема
    рішення відповідь питання ідея план список ім'я місце книга музика фільм гра гроші ціна швидко
    """.split(whereSeparator: \.isWhitespace).map(String.init))

    // MARK: - Curated Offline Word Lists

    private static let englishWordList = """
    the be to of and a in that have i it for not on with he as you do at this but his by from they we
    say her she or an will my one all would there their what so up out if about who get which go me
    when make can like time no just him know take people into year your good some could them see other
    than then now look only come its over think also back after use two how our work first well way
    even new want because any these give day most us is are was were been being am had has did does
    done doing going got getting went gone came coming made making said saying told telling asked
    asking saw seen looking found find finding gave given taking took knew known thought thinking
    felt feel feeling tried try trying left leave leaving called call calling kept keep keeping let
    began begin seem seemed help helped talk talked turn turned start started show showed hear heard
    play played run ran running move moved live lived believe hold held bring brought happen happened
    write wrote written provide sit sat stand stood lose lost pay paid meet met include continue set
    learn learned change changed lead led understand understood watch watched follow followed stop
    stopped create created speak spoke read allow add added spend spent grow grew open opened walk
    walked win won offer remember love loved consider appear buy bought wait waited serve die send
    sent expect build built stay fall fell cut reach kill remain suggest raise pass sell require
    report decide pull return explain hope develop carry break receive agree support hit produce eat
    cover catch draw choose hello hi hey bye goodbye thanks thank please sorry welcome yes yeah yep
    nope maybe sure great nice awesome cool fine good morning afternoon evening night today tomorrow
    yesterday week month hour minute second moment right wrong true false real check need needs
    needed want wants wanted work works working worked home house room office meeting project task
    code file files folder window screen keyboard mouse layout switch switcher language english
    russian hebrew message email mail chat call phone laptop computer internet server client data
    system update version release build error issue problem fix solution answer question idea plan
    note notes list item name place world country city street friend friends family person man woman
    child children boy girl food water coffee tea lunch dinner breakfast book page story music movie
    game sport money price cost free fast slow quick easy hard simple complex small big large little
    long short high low old young early late next last same different important possible ready busy
    happy sad tired angry afraid best better worse worst very really quite much many more less few
    several every each both either neither between among through during before while since until
    without within along across around behind under above near far here where why whose whom myself
    yourself himself herself itself ourselves themselves something anything nothing everything someone
    anyone everyone nobody somewhere anywhere nowhere always never often sometimes usually already
    still yet soon again almost enough too else instead however although though whether unless
    don't doesn't didn't won't wouldn't can't couldn't shouldn't isn't aren't wasn't weren't haven't
    hasn't hadn't i'm you're he's she's it's we're they're i've you've we've they've i'll you'll
    he'll she'll we'll they'll i'd you'd he'd she'd we'd they'd that's there's here's what's who's
    let's
    """

    private static let russianWordList = """
    и в во не что он на я с со как а то все всё она так его но да ты к у же вы за бы по только ее её
    мне было вот от меня еще ещё нет о из ему теперь когда даже ну вдруг ли если уже или ни быть был
    него до вас нибудь опять уж вам ведь там потом себя ничего ей может они тут где есть надо ней для
    мы тебя их чем была сам чтоб без будто чего раз тоже себе под будет ж тогда кто этот того потому
    этого какой совсем ним здесь этом один почти мой тем чтобы нее неё сейчас были куда зачем всех
    никогда можно при наконец два об другой хоть после над больше тот через эти нас про всего них
    какая много разве три эту моя впрочем хорошо свою этой перед иногда лучше чуть том нельзя такой
    им более всегда конечно всю между привет здравствуй здравствуйте пока досвидания спасибо пожалуйста
    извини извините простите доброе добрый добрая утро день вечер ночь ночи дела нормально отлично
    супер хорошо плохо ладно понятно ясно точно верно правда конечно возможно наверное кажется думаю
    знаю хочу могу нужно надо должен должна должны стоит давайте давай скажи расскажи покажи помоги
    помогите посмотри подожди минутку секунду сейчас сегодня завтра вчера скоро потом рано поздно
    утром днем днём вечером ночью неделя месяц год года лет время времени час часа часов минута минут
    человек люди людей друг друзья подруга семья мама папа брат сестра дом дома квартира комната улица
    город страна мир работа работы работать офис встреча проект задача код файл файлы папка окно экран
    клавиатура мышь раскладка язык русский английский иврит сообщение письмо почта чат звонок телефон
    компьютер ноутбук интернет сервер данные система обновление версия ошибка проблема решение ответ
    вопрос идея план заметка список имя место книга музыка фильм игра деньги цена бесплатно быстро
    медленно легко сложно просто маленький большой новый старый хороший плохой важный готовый занят
    занята рад рада устал устала люблю нравится хочу хочешь хочет хотим хотите хотят делаю делаешь
    делает делаем делают сделать делать иду идешь идёт идем идём идут пойти идти пришел пришёл пришла
    приду прийти вижу видишь видит видеть смотрю смотришь смотрит смотреть говорю говоришь говорит
    говорить сказал сказала сказать написал написала написать пишу пишешь пишет писать читаю читать
    работает работать работает купил купить кушать есть пить кофе чай вода еда обед ужин завтрак
    жизнь жить живу живет живёт любовь любить счастье удача здоровье успех начало конец часть сторона
    голова рука глаз слово слова текст смысл пример случай способ результат проверка тест запуск
    приложение программа утилита меню панель кнопка настройка настройки
    """

    private static let hebrewWordList = """
    של את על לא עם הוא היא זה אני גם כל או כי אם יש מה רק עוד כבר אבל הם הן אתה אתם אתן אנחנו
    לו לה להם להן לי לך לנו לכם שלי שלך שלו שלה שלנו שלכם שלהם יותר פחות מאוד הרבה קצת לפני אחרי
    בין תחת מעל ליד מול בתוך מחוץ אצל אל מן כמו כמעט תמיד לפעמים אף פעם אולי בטח כן לאו דווקא
    שלום היי הלו בוקר טוב צהריים ערב לילה טובים תודה רבה בבקשה סליחה מזל בהצלחה להיתראות ביי
    מה נשמע קורה שלומך שלומכם בסדר מעולה מצוין סבבה אחלה נהדר יופי מגניב חבל נורא קשה קל פשוט
    מהר לאט גדול קטן חדש ישן יפה מכוער חם קר ארוך קצר גבוה נמוך חזק חלש נכון שגוי אמת שקר חשוב
    מעניין משעמם מוכן עסוק פנוי שמח עצוב עייף רעב צמא עכשיו היום מחר אתמול שלשום בקרוב מוקדם מאוחר
    זמן שניה דקה שעה יום ימים שבוע שבועות חודש חודשים שנה שנים רגע אדם אנשים איש אישה ילד ילדה
    ילדים חבר חברה חברים משפחה אבא אמא אח אחות בית דירה חדר רחוב עיר מדינה עולם מקום דרך צד
    עבודה משרד פגישה פרויקט משימה קוד קובץ קבצים תיקייה חלון מסך מקלדת עכבר שפה עברית אנגלית
    רוסית הודעה מייל דואר שיחה טלפון מחשב אינטרנט שרת מערכת עדכון גרסה תקלה בעיה פתרון תשובה
    שאלה רעיון תוכנית רשימה שם ספר עמוד סיפור מוזיקה סרט משחק כסף מחיר חינם אוכל מים קפה תה
    ארוחה בוקר צהריים ערב אפשר צריך צריכה צריכים רוצה רוצים יכול יכולה יכולים יודע יודעת יודעים
    חושב חושבת חושבים אומר אומרת אומרים עושה עושים הולך הולכת הולכים בא באה באים רואה רואים שומע
    שומעים מדבר מדברת מדברים כותב כותבת כותבים קורא קוראת קוראים עובד עובדת עובדים לומד לומדת
    אוהב אוהבת אוהבים נותן לוקח שולח מקבל פותח סוגר מתחיל מסיים מנסה מצליח עוזר שואל עונה מסביר
    מבין מבינה זוכר שוכח מחכה מגיע יוצא נכנס עולה יורד יושב עומד גר חי מת למה איך איפה מתי מי
    כמה איזה איזו אלו אלה זאת זו כאן פה שם ככה כך עדיין בכלל בעצם בדיוק לגמרי ממש פשוט יאללה
    רגע שניה דקה בדיקה הרצה אפליקציה תפריט הגדרות החלפה אוטומטית מקש מקשים מילה מילים טקסט
    """
}
