#!/usr/bin/env bash
# Інсталятор суддівського Linux.
#   sudo ./install.sh            показує план, питає і ставить
#   ./install.sh --proba         лише показує план, нічого не змінює
# Можна запускати повторно: готове пропускає, твоїх файлів не затирає.
set -Eeuo pipefail

TUT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
STAN=/var/lib/sud-installer
KONF=/etc/sud-minvaibvet
PROBA=0 TAK=0 BLOK=nema KORYSTUVACH="${SUDO_USER:-}"
BEZ=" "
VIDKLADENO=()

kazhy()  { printf '%s\n' "$*"; }
krok()   { printf '\n== %s\n' "$*"; }
stop()   { printf '\nСтоп: %s\n' "$*" >&2; exit 1; }
bez()    { [[ "$BEZ" == *" $1 "* ]]; }
trap 'printf "\nСтоп: команда не спрацювала (рядок %s). Зроблене лишилось на місці, інсталятор можна запустити ще раз.\n" "$LINENO" >&2' ERR

dopomoha() { cat <<'E'
Інсталятор суддівського Linux: Apple, Microsoft і Claude судять, Google опонент.

  sudo ./install.sh                показує план, питає і ставить
  ./install.sh --proba             лише план, нічого не змінює (sudo не треба)

  --bez claude                     пропустити частину. Так само: microsoft, apple,
                                   poshta, kantseliariia, sud. Можна кілька разів
  --tak                            не питати, одразу ставити
  --blok-google                    закрити сайти Google на цьому комп'ютері.
                                   Перестануть працювати й твої Gmail, Drive, YouTube
  --vidkryty-google                зняти це блокування
  --korystuvach ІМ'Я               для кого ставити, якщо запускаєш не через sudo
  --dopomoha                       ця довідка
E
}

while [ $# -gt 0 ]; do
  case "$1" in
    --proba|--dry-run) PROBA=1 ;;
    --tak|--yes) TAK=1 ;;
    --bez) [ $# -ge 2 ] || stop "після --bez назви, що пропустити."
           case "$2" in claude|microsoft|apple|poshta|kantseliariia|sud) BEZ+="$2 " ;;
             *) stop "не знаю частини «$2». Є: claude, microsoft, apple, poshta, kantseliariia, sud." ;; esac
           shift ;;
    --blok-google) BLOK=tak ;;
    --vidkryty-google) BLOK=zniaty ;;
    --korystuvach) [ $# -ge 2 ] || stop "після --korystuvach напиши ім'я користувача."
                   KORYSTUVACH="$2"; shift ;;
    --dopomoha|--help|-h) dopomoha; exit 0 ;;
    *) stop "не знаю ключа «$1». Довідка: ./install.sh --dopomoha" ;;
  esac
  shift
done

# ---------- Перевірка комп'ютера ----------

[ "$(uname -s)" = Linux ] || stop "це не Linux. Запусти інсталятор у вікні з Linux, а не в терміналі Mac."
command -v apt-get >/dev/null || stop "потрібна система з apt: Ubuntu, Linux Mint або Debian."
[ -r /etc/os-release ] || stop "не бачу /etc/os-release, тож не знаю, яка це система."
# shellcheck disable=SC1091
. /etc/os-release
SYSTEMA="${PRETTY_NAME:-$ID}"
ARKH="$(dpkg --print-architecture)"
case "$ARKH" in
  amd64|arm64) ;;
  *) stop "процесор $ARKH не підходить: Claude і Microsoft випускають програми лише для amd64 та arm64." ;;
esac
BAZA=insha
case " $ID ${ID_LIKE:-} " in
  *" ubuntu "*) BAZA=ubuntu ;;
  *" debian "*) BAZA=debian ;;
esac
[ "$BAZA" != insha ] || stop "$SYSTEMA не схожа ні на Ubuntu, ні на Debian. Нічого не змінюю."
PEREVIRENO=0
case "$ID:${VERSION_ID:-}" in ubuntu:22.04|ubuntu:24.04|ubuntu:26.04) PEREVIRENO=1 ;; esac
if [ "$ID" = ubuntu ] && dpkg --compare-versions "${VERSION_ID:-0}" lt 22.04; then
  stop "$SYSTEMA застара: програмі Claude треба Ubuntu 22.04 або новішу."
fi
if [ "$ID" = debian ] && dpkg --compare-versions "${VERSION_ID:-99}" lt 12; then
  stop "$SYSTEMA застара: програмі Claude треба Debian 12 або новіший."
fi

if [ "$PROBA" = 0 ]; then
  [ "$(id -u)" -eq 0 ] || stop "потрібен sudo. Набери: sudo bash \"$TUT/install.sh\". Лише подивитися план: bash \"$TUT/install.sh\" --proba"
  [ -n "$KORYSTUVACH" ] && [ "$KORYSTUVACH" != root ] ||
    stop "не бачу, для кого ставити. Зайди своїм користувачем і запусти через sudo."
fi
[ -n "$KORYSTUVACH" ] || KORYSTUVACH="$(id -un)"
id -- "$KORYSTUVACH" >/dev/null 2>&1 || stop "користувача «$KORYSTUVACH» на цьому комп'ютері нема."
DIM="$(getent passwd "$KORYSTUVACH" | cut -d: -f6)"

# Усе, що лежить у домашній теці, створює сам користувач, а не root.
iak_ty() { runuser -u "$KORYSTUVACH" -- env HOME="$DIM" USER="$KORYSTUVACH" LOGNAME="$KORYSTUVACH" \
             PATH="$DIM/.local/bin:/usr/local/bin:/usr/bin:/bin:/snap/bin" "$@"; }

# ---------- Читаємо списки ----------

obrizaty() { local s="$1"; s="${s#"${s%%[![:space:]]*}"}"; printf '%s' "${s%"${s##*[![:space:]]}"}"; }
ie_paket() { [ "$(dpkg-query -W -f='${db:Status-Status}' "$1" 2>/dev/null || true)" = installed ]; }

declare -A CHOHO PAKETY_VID
STAVYTY=() VZHE=() NE_DLIA_NAS=()
nomer=0
while IFS= read -r riadok || [ -n "$riadok" ]; do
  nomer=$((nomer + 1))
  riadok="${riadok%$'\r'}"
  [ -n "$(obrizaty "${riadok%%#*}")" ] || continue
  IFS='|' read -r khto dlia paket navishcho <<<"$riadok"
  khto="$(obrizaty "$khto")" dlia="$(obrizaty "$dlia")" paket="$(obrizaty "$paket")"
  CHOHO["$paket"]="$(obrizaty "${navishcho:-}")"
  case "$khto" in claude|microsoft|apple|poshta|kantseliariia) ;;
    *) stop "spysok.txt, рядок $nomer: не знаю, хто такий «$khto»." ;; esac
  case "$dlia" in vsi|amd64|arm64) ;; *) stop "spysok.txt, рядок $nomer: процесор буває vsi, amd64 або arm64." ;; esac
  [[ "$paket" =~ ^[a-z0-9][a-z0-9+.-]+$ ]] || stop "spysok.txt, рядок $nomer: «$paket» не схоже на назву пакета."
  case "$paket" in google-*|chromium*|chrome-*)
    stop "spysok.txt, рядок $nomer: «$paket» від опонента. Google у цьому суді не ставимо." ;; esac
  bez "$khto" && continue
  if [ "$dlia" != vsi ] && [ "$dlia" != "$ARKH" ]; then NE_DLIA_NAS+=("$paket"); continue; fi
  if [ "$paket" = thunderbird ]; then
    # Пакет apt на Ubuntu може бути лише вказівником на snap, сам по собі він не поштовик
    if [ -e /snap/bin/thunderbird ] ||
       { ie_paket thunderbird && [[ "$(dpkg-query -W -f='${Version}' thunderbird)" != *snap* ]]; }; then
      VZHE+=("$paket"); continue
    fi
    STAVYTY+=("$paket"); PAKETY_VID["$khto"]+="$paket "; continue
  fi
  if [ "$paket" = claude-code ] && ! ie_paket claude-code &&
     { [ -e "$DIM/.local/bin/claude" ] || [ -e /usr/local/bin/claude ]; }; then
    VZHE+=("claude-code (власна установка)"); continue
  fi
  if ie_paket "$paket"; then VZHE+=("$paket"); continue; fi
  STAVYTY+=("$paket"); PAKETY_VID["$khto"]+="$paket "
done < "$TUT/spysok.txt"

IARLYKY=()
while IFS= read -r riadok || [ -n "$riadok" ]; do
  riadok="${riadok%$'\r'}"
  case "$(obrizaty "$riadok")" in ''|'#'*) continue ;; esac
  IFS='|' read -r iid nazva adresa <<<"$riadok"
  iid="$(obrizaty "$iid")" nazva="$(obrizaty "$nazva")" adresa="$(obrizaty "$adresa")"
  [[ "$iid" =~ ^[a-z0-9-]+$ ]] || stop "iarlyky.txt: «$iid» пиши латинкою, цифрами й дефісом."
  [[ "$adresa" =~ ^https://[A-Za-z0-9./_~=?\&-]+$ ]] || stop "iarlyky.txt: адреса «$adresa» має починатися з https:// і не мати пробілів."
  [[ "$nazva" != *\\* && -n "$nazva" ]] || stop "iarlyky.txt: у ярлика «$iid» негодяща назва."
  IARLYKY+=("$iid|$nazva|$adresa")
done < "$TUT/iarlyky.txt"

# Опонент: лише дивимось, нічого не видаляємо
OPONENT="$( { dpkg-query -W -f='${db:Status-Status} ${Package}\n' 'google-*' 'chromium*' 2>/dev/null || true; } |
  awk '$1=="installed"{print $2}' | sort -u | tr '\n' ' ')"
if grep -rqsE '^[^#]*(dl\.google\.com|packages\.cloud\.google\.com)' /etc/apt/sources.list /etc/apt/sources.list.d; then
  OPONENT+="(джерело пакетів Google в apt)"
fi

# ---------- План ----------

kazhy "СУД ІДЕ. Прошу встати."
kazhy "Система: $SYSTEMA, процесор $ARKH. Ставлю для користувача: $KORYSTUVACH"
[ "$PEREVIRENO" = 1 ] || kazhy "Увага: на цій системі інсталятор не перевіряли. Перевірені: Ubuntu 22.04, 24.04 і 26.04."

plan() { # хто, заголовок
  local p; bez "$1" && { kazhy "$2: пропускаю"; return; }
  [ -n "${PAKETY_VID[$1]:-}" ] || { kazhy "$2: нового нічого"; return; }
  kazhy "$2:"
  for p in ${PAKETY_VID[$1]}; do printf '   %-24s %s\n' "$p" "${CHOHO[$p]}"; done
}
krok "Що поставлю"
plan claude        "Суддя Claude (downloads.claude.ai)"
plan microsoft     "Суддя Microsoft (packages.microsoft.com, cli.github.com)"
plan apple         "Суддя Apple (відкриті програми з Ubuntu, не від Apple)"
plan poshta        "Поштовик"
plan kantseliariia "Канцелярія (сховище системи)"
[ ${#VZHE[@]} -eq 0 ] || kazhy "Уже є: ${VZHE[*]}"
[ ${#NE_DLIA_NAS[@]} -eq 0 ] || kazhy "Для процесора $ARKH не випускають: ${NE_DLIA_NAS[*]}"

krok "Що зміню"
kazhy "   ярлики в меню: $(printf '%s, ' "${IARLYKY[@]}" | sed -E 's/[a-z0-9-]+\|([^|]*)\|[^,]*/\1/g; s/, $//')"
kazhy "   команди posta, integrator, kerovanist у /usr/local/bin"
kazhy "   пошук у Firefox: DuckDuckGo замість Google. Змінити можна в самому Firefox"
if [[ " ${PAKETY_VID[microsoft]:-} " == *" microsoft-edge-stable "* ]]; then kazhy "   браузер за замовчуванням: Edge"; fi
if bez sud; then kazhy "   палати й реєстр постанов: пропускаю"; else
  kazhy "   палати в /srv/minvaibvet і реєстр постанов у $DIM/sud-minvaibvet, команда sud"; fi

krok "Опонент: Google"
kazhy "   Нічого від Google не ставлю. Твої Gmail, Drive і YouTube у браузері працюють."
[ -z "$OPONENT" ] || kazhy "   Уже є на комп'ютері, не чіпаю: $OPONENT"
case "$BLOK" in
  tak)    kazhy "   ЗАКРИЮ сайти з google-domeny.txt. Gmail, Drive і YouTube теж не відкриються, і в поштовику." ;;
  zniaty) kazhy "   Зніму блокування сайтів Google." ;;
esac

if [ "$PROBA" = 1 ]; then
  SUD_SKLAD="$TUT/sklad.conf" python3 "$TUT/bin/kerovanist" perevirka 2>/dev/null || true
  krok "Це була проба, нічого не змінено."; exit 0
fi

VILNO=$(df -Pk /usr | awk 'NR==2{print int($4/1048576)}')
[ "$VILNO" -ge 8 ] || kazhy "Увага: на диску лише $VILNO ГБ вільно, а повний набір займає кілька гігабайтів."
if [ "$TAK" = 0 ]; then
  printf '\nСтавимо? Напиши «так»: '
  read -r vidpovid || vidpovid=""
  case "$vidpovid" in так|Так|ТАК|т|y|Y|yes) ;; *) kazhy "Нічого не змінено."; exit 0 ;; esac
fi

# ---------- Встановлення ----------

install -d -m 755 "$STAN"
zanotuvaty() { grep -qsxF -- "$2" "$STAN/$1" || printf '%s\n' "$2" >> "$STAN/$1"; }
apt_stav() { DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=l apt-get install -y -q \
               -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold "$@"; }

postavyty() { # ставить пакети, яких ще нема, і занотовує їх для uninstall.sh
  local p ie brak=() novi=() kliuchi=()
  while [[ "${1:-}" == --* ]]; do kliuchi+=("$1"); shift; done
  for p in "$@"; do ie_paket "$p" || brak+=("$p"); done
  [ ${#brak[@]} -gt 0 ] || return 0
  ie=" $(apt-cache madison "${brak[@]}" 2>/dev/null | awk '{print $1}' | sort -u | tr '\n' ' ') "
  for p in "${brak[@]}"; do
    if [[ "$ie" == *" $p "* ]]; then novi+=("$p"); continue; fi
    kazhy "   $p: такого пакета тут нема, пропускаю"; VIDKLADENO+=("$p: для цієї системи його нема в сховищі")
  done
  [ ${#novi[@]} -gt 0 ] || return 0
  for p in "${novi[@]}"; do zanotuvaty pakety "$p"; done
  apt_stav "${kliuchi[@]}" "${novi[@]}"
}

# Додає сховище виробника. Ключ беремо з його сайту і звіряємо відбиток
# із тим, що виробник опублікував. Чужий ключ далі не пройде.
skhovyshche() { # назва, файл ключа, адреса ключа, "відбитки", файл джерела, текст джерела
  local nazva="$1" kliuch="$2" adresa="$3" dozvoleni="$4" fail="$5" tekst="$6" tymch vidbytky v novyi=1
  tymch="$(mktemp -d)"
  curl --proto '=https' --tlsv1.2 -fsSL --retry 2 --connect-timeout 20 -o "$tymch/kliuch" "$adresa" || {
    rm -rf -- "$tymch"; stop "не можу завантажити ключ: $adresa. Перевір інтернет і запусти ще раз, або пропусти цю частину ключем --bez."; }
  vidbytky="$(GNUPGHOME="$tymch" gpg --batch --show-keys --with-colons "$tymch/kliuch" 2>/dev/null |
              awk -F: '$1=="pub"{p=1} $1=="fpr"&&p{print $10;p=0}')" || vidbytky=""
  [ -n "$vidbytky" ] || { rm -rf -- "$tymch"; stop "$nazva: замість ключа прийшло щось інше. Нічого не додаю."; }
  for v in $vidbytky; do
    [[ " $dozvoleni " == *" $v "* ]] || { rm -rf -- "$tymch"; stop "$nazva: відбиток ключа $v не той, що опублікував виробник. Нічого не додаю."; }
  done
  install -d -m 755 "$(dirname "$kliuch")"
  if [ "${kliuch##*.}" = gpg ]; then
    GNUPGHOME="$tymch" gpg --batch --yes --dearmor -o "$tymch/bin" < "$tymch/kliuch" 2>/dev/null || cp "$tymch/kliuch" "$tymch/bin"
    mv "$tymch/bin" "$tymch/kliuch"
  fi
  [ ! -e "$fail" ] || novyi=0
  if [ ! -e "$kliuch" ]; then zanotuvaty faily "$kliuch"; fi
  install -m 644 "$tymch/kliuch" "$kliuch"
  rm -rf -- "$tymch"
  if [ "$novyi" = 1 ]; then printf '%s\n' "$tekst" > "$fail"; chmod 644 "$fail"; zanotuvaty faily "$fail"; fi
  if ! apt-get update -q -o Dir::Etc::sourcelist="$fail" -o Dir::Etc::sourceparts=- \
         -o APT::Get::List-Cleanup=0 -o APT::Update::Error-Mode=any; then
    [ "$novyi" = 0 ] || rm -f -- "$fail"
    stop "$nazva: сховище не відповіло або підпис не зійшовся. Запусти ще раз пізніше або пропусти цю частину ключем --bez."
  fi
  kazhy "   $nazva: ключ звірено, сховище додано"
}
treba() { [[ " ${PAKETY_VID[$1]:-} " == *" $2 "* ]]; }

krok "1. Підготовка"
apt-get update -q
postavyty ca-certificates curl gnupg python3 git xdg-utils desktop-file-utils

ANTHROPIC=31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE
MICROSOFT="BC528686B50D79E339D3721CEB3E94ADBE1229CF AA86F75E427A19DD33346403EE4D7792F748182B"
GITHUB="2C6106201985B60E6C7AC87323F3D4EA75716059 7F38BBB59D064DBCB3D84D725612B36462313325"

krok "2. Слово має суддя Claude"
if treba claude claude-code; then
  skhovyshche "Claude Code" /etc/apt/keyrings/claude-code.asc https://downloads.claude.ai/keys/claude-code.asc "$ANTHROPIC" \
    /etc/apt/sources.list.d/claude-code.list \
    "deb [signed-by=/etc/apt/keyrings/claude-code.asc] https://downloads.claude.ai/claude-code/apt/stable stable main"
  postavyty claude-code
fi
if treba claude claude-desktop; then
  skhovyshche "Програма Claude" /usr/share/keyrings/claude-desktop-archive-keyring.asc https://downloads.claude.ai/claude-desktop/key.asc "$ANTHROPIC" \
    /etc/apt/sources.list.d/claude-desktop.list \
    "deb [arch=amd64,arm64 signed-by=/usr/share/keyrings/claude-desktop-archive-keyring.asc] https://downloads.claude.ai/claude-desktop/apt/stable stable main"
  if [ -e /dev/kvm ]; then
    postavyty claude-desktop
  else
    # Без /dev/kvm віртуальна машина для Cowork не запуститься, тож її пакетів не тягнемо.
    # gnome-keyring потрібен, щоб програма пам'ятала твій вхід.
    postavyty --no-install-recommends claude-desktop gnome-keyring
    ! ie_paket claude-desktop || VIDKLADENO+=("Cowork у програмі Claude: тут нема апаратної віртуалізації. Чат і Claude Code працюють без неї")
  fi
fi
[ -n "${PAKETY_VID[claude]:-}" ] || kazhy "   нового нічого"

krok "3. Слово має суддя Microsoft"
MSKLIUCH=/usr/share/keyrings/microsoft.gpg
if treba microsoft code; then
  skhovyshche "VS Code" "$MSKLIUCH" https://packages.microsoft.com/keys/microsoft.asc "$MICROSOFT" /etc/apt/sources.list.d/vscode.sources \
"Types: deb
URIs: https://packages.microsoft.com/repos/code
Suites: stable
Components: main
Architectures: amd64,arm64,armhf
Signed-By: $MSKLIUCH"
  postavyty code
fi
if treba microsoft microsoft-edge-stable; then
  skhovyshche "Edge" "$MSKLIUCH" https://packages.microsoft.com/keys/microsoft.asc "$MICROSOFT" /etc/apt/sources.list.d/microsoft-edge.sources \
"Types: deb
URIs: https://packages.microsoft.com/repos/edge
Suites: stable
Components: main
Architectures: amd64
Signed-By: $MSKLIUCH"
  # Записуємо, який браузер був основним, щоб uninstall.sh міг його повернути
  if [ ! -s "$STAN/brauzer" ]; then
    iak_ty xdg-mime query default x-scheme-handler/https > "$STAN/brauzer" 2>/dev/null || true
    [ -s "$STAN/brauzer" ] || echo nema > "$STAN/brauzer"
  fi
  postavyty microsoft-edge-stable
fi
if treba microsoft gh; then
  skhovyshche "GitHub" /etc/apt/keyrings/githubcli-archive-keyring.gpg https://cli.github.com/packages/githubcli-archive-keyring.gpg "$GITHUB" \
    /etc/apt/sources.list.d/github-cli.list \
    "deb [arch=$ARKH signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main"
  postavyty gh
fi
[ -n "${PAKETY_VID[microsoft]:-}" ] || kazhy "   нового нічого"

krok "4. Слово має суддя Apple"
# shellcheck disable=SC2086
postavyty ${PAKETY_VID[apple]:-}

krok "5. Канцелярія"
# shellcheck disable=SC2086
postavyty ${PAKETY_VID[kantseliariia]:-}

krok "6. Поштовик"
if treba poshta thunderbird; then
  # На Ubuntu 24.04 і новіших пакет apt лише викликає snap, тож кличемо snap напряму.
  KANDYDAT="$(apt-cache policy thunderbird | awk '$1=="Candidate:"{print $2}')"
  if [[ "$KANDYDAT" == *snap* ]]; then
    if command -v snap >/dev/null && snap version >/dev/null 2>&1 && snap wait system seed.loaded 2>/dev/null; then
      snap install thunderbird
      zanotuvaty pakety snap:thunderbird
    else
      kazhy "   Thunderbird для Ubuntu є лише як snap, а snap тут не працює. Пропускаю."
      VIDKLADENO+=("Thunderbird: потрібен робочий snap")
    fi
  else
    postavyty thunderbird
  fi
fi

krok "7. Команди, ярлики, браузер"
poklasty() { # звідки, куди, права
  if [ ! -e "$2" ]; then zanotuvaty faily "$2"; fi
  install -D -m "$3" -- "$1" "$2"
}
poklasty "$TUT/bin/posta" /usr/local/bin/posta 755
poklasty "$TUT/bin/kerovanist" /usr/local/bin/kerovanist 755
if [ ! -e /usr/local/bin/integrator ]; then
  ln -s posta /usr/local/bin/integrator; zanotuvaty faily /usr/local/bin/integrator
fi
TYMCH="$(mktemp)"
for i in "${IARLYKY[@]}"; do
  IFS='|' read -r iid nazva adresa <<<"$i"
  printf '[Desktop Entry]\nType=Application\nName=%s\nComment=Відкриває %s у браузері\nExec=xdg-open "%s"\nIcon=web-browser\nTerminal=false\nCategories=Network;\n' \
    "$nazva" "$nazva" "$adresa" > "$TYMCH"
  poklasty "$TYMCH" "/usr/share/applications/sud-$iid.desktop" 644
done
rm -f -- "$TYMCH"
update-desktop-database -q /usr/share/applications || true
if [ ! -e /etc/firefox/policies/policies.json ]; then
  poklasty "$TUT/shablon/firefox-policies.json" /etc/firefox/policies/policies.json 644
elif ! cmp -s "$TUT/shablon/firefox-policies.json" /etc/firefox/policies/policies.json; then
  kazhy "   У Firefox уже є свої правила, не чіпаю"
fi
if ie_paket microsoft-edge-stable && [ -s "$STAN/brauzer" ] && [ ! -e "$STAN/brauzer-hotovo" ]; then
  iak_ty mkdir -p "$DIM/.config"
  iak_ty xdg-mime default microsoft-edge.desktop x-scheme-handler/http x-scheme-handler/https text/html ||
    kazhy "   Не вийшло зробити Edge основним, вибери його в налаштуваннях системи"
  touch "$STAN/brauzer-hotovo"
fi
kazhy "   готово"

if ! bez sud; then
  krok "8. Палати й реєстр постанов"
  # Спершу перевіряємо склад, і лише тоді замінюємо чинний
  SUD_SKLAD="$TUT/sklad.conf" python3 "$TUT/bin/kerovanist" perevirka >/dev/null
  if [ -e "$KONF/sklad.conf" ] && ! cmp -s "$TUT/sklad.conf" "$KONF/sklad.conf"; then
    cp -p "$KONF/sklad.conf" "$KONF/sklad.conf.poperednii"
    kazhy "   склад змінився, попередній лежить у $KONF/sklad.conf.poperednii"
  fi
  poklasty "$TUT/sklad.conf" "$KONF/sklad.conf" 644
  /usr/local/bin/kerovanist zasnuvaty --vlasnyk "$KORYSTUVACH"
  SUDDIM="$DIM/sud-minvaibvet"
  iak_ty mkdir -p "$SUDDIM/tools" "$SUDDIM/shablon" "$SUDDIM/postanovy" "$DIM/.local/bin"
  # sud.py читаємо як root, а пишемо як користувач: тека репозиторію може бути йому недоступна
  if iak_ty test -e "$SUDDIM/tools/sud.py" && ! iak_ty cat "$SUDDIM/tools/sud.py" | cmp -s - "$TUT/bin/sud.py"; then
    iak_ty cp "$SUDDIM/tools/sud.py" "$SUDDIM/tools/sud.py.poperednii"
  fi
  # shellcheck disable=SC2016
  iak_ty sh -c 'cat > "$1" && chmod 755 "$1"' _ "$SUDDIM/tools/sud.py" < "$TUT/bin/sud.py"
  if ! iak_ty test -e "$SUDDIM/shablon/postanova.md"; then
    # shellcheck disable=SC2016
    iak_ty sh -c 'cat > "$1"' _ "$SUDDIM/shablon/postanova.md" < "$TUT/shablon/postanova.md"
  fi
  if ! iak_ty test -e "$DIM/.local/bin/sud" || iak_ty test -L "$DIM/.local/bin/sud"; then
    iak_ty ln -sfn "$SUDDIM/tools/sud.py" "$DIM/.local/bin/sud"
  else
    kazhy "   $DIM/.local/bin/sud уже зайнято чимось іншим, не чіпаю"
  fi
  iak_ty python3 "$SUDDIM/tools/sud.py" init
  iak_ty env GIT_TERMINAL_PROMPT=0 python3 "$SUDDIM/tools/sud.py" import ||
    VIDKLADENO+=("накази Новинарні не підтягнулись. Пізніше набери: sud import")
fi

HOSTY_POCH="# >>> суд: опонент Google" HOSTY_KIN="# <<< суд: опонент Google"
if [ "$BLOK" != nema ]; then
  krok "9. Опонент"
  TYMCH="$(mktemp)"
  sed "/^$HOSTY_POCH\$/,/^$HOSTY_KIN\$/d" /etc/hosts > "$TYMCH"
  if [ "$BLOK" = tak ]; then
    { echo "$HOSTY_POCH"
      grep -E '^[a-z0-9.-]+$' "$TUT/google-domeny.txt" | sed 's/^/0.0.0.0 /; p; s/^0\.0\.0\.0/::/'
      echo "$HOSTY_KIN"; } >> "$TYMCH"
  fi
  cat "$TYMCH" > /etc/hosts; rm -f -- "$TYMCH"
  if [ "$BLOK" = tak ]; then kazhy "   сайти Google закрито. Відкрити: sudo bash install.sh --vidkryty-google"
  else kazhy "   блокування знято"; fi
fi

# ---------- Вирок ----------

krok "Вирок: суд засідає"
if [ ${#VIDKLADENO[@]} -gt 0 ]; then
  kazhy "Відкладено:"; printf '   %s\n' "${VIDKLADENO[@]}"
fi
cat <<'E'
Далі твої кроки:
   1. Вийди із системи й зайди знову, щоб запрацювали права палат.
   2. Увійди у свої програми сам: claude, gh auth login, VS Code.
   3. Додай скриньки, кожну окремо:  posta dodaty "Навчання" gmail
Корисне:
   integrator       скільки пошти розібрано, у %
   kerovanist       хто яку посаду тримає
   sud spysok       усі акти суду
Прибрати все: sudo bash uninstall.sh
E
