#!/bin/bash
# ==============================================================================
#
#  ██╗  ██╗██╗   ██╗ ██████╗ ███████╗██████╗  █████╗  ██████╗ ███████╗███████╗
#  ██║  ██║██║   ██║██╔════╝ ██╔════╝██╔══██╗██╔══██╗██╔════╝ ██╔════╝██╔════╝
#  ███████║██║   ██║██║  ███╗█████╗  ██████╔╝███████║██║  ███╗█████╗  ███████╗
#  ██╔══██║██║   ██║██║   ██║██╔══╝  ██╔═══╝ ██╔══██║██║   ██║██╔══╝  ╚════██║
#  ██║  ██║╚██████╔╝╚██████╔╝███████╗██║     ██║  ██║╚██████╔╝███████╗███████║
#  ╚═╝  ╚═╝ ╚═════╝  ╚═════╝ ╚══════╝╚═╝     ╚═╝  ╚═╝ ╚═════╝ ╚══════╝╚══════╝
#
#  ███████╗███████╗████████╗██╗   ██╗██████╗
#  ██╔════╝██╔════╝╚══██╔══╝██║   ██║██╔══██╗
#  ███████╗█████╗     ██║   ██║   ██║██████╔╝
#  ╚════██║██╔══╝     ██║   ██║   ██║██╔═══╝
#  ███████║███████╗   ██║   ╚██████╔╝██║
#  ╚══════╝╚══════╝   ╚═╝    ╚═════╝ ╚═╝
#
# ==============================================================================
#  SCRIPT........: hugepages_setup.sh
#  VERSION.......: 1.1.1
#  RELEASE DATE..: 2026-12-11
#  LICENSE.......: MIT (uso livre para ambientes corporativos)
#  AUTHOR........: BRABO IT Data Solutions
#  EMAIL.........: acaciolr@gmail.com
#  REPOSITORY....: https://github.com/acaciolr/hugepages_setup
#  CLASSIFICATION: Operations / Database / Kernel Tuning
#  SEVERITY......: Homologation required - see audit report
# ==============================================================================
#
#  DESCRIÇÃO GERAL
#  ---------------
#  Automação completa e idempotente da configuração de HugePages (HugeTLB)
#  em servidores Linux (RHEL, Oracle Linux, Rocky, AlmaLinux) destinados
#  a hospedar Oracle Database, incluindo o ambiente Oracle Exadata.
#
#  O script consolida as melhores práticas de:
#    • MOS Doc ID 401749.1 — hugepages_settings.sh (Oracle Support)
#    • MOS Doc ID 749851.1 — AMM e HugePages (incompatibilidade)
#    • Guia oficial Red Hat 9.5 + Oracle 19c (HugePages passo a passo)
#    • Oracle Exadata System Software 24.x / 25.x (UEK7+)
#    • Oracle Database 19c / 23ai — USE_LARGE_PAGES=ONLY
#
# ==============================================================================
#  OBJETIVO
#  --------
#  Calcular, aplicar e validar a configuração de HugePages para a SGA do
#  Oracle Database, reduzindo fragmentação de memória, eliminando swap
#  da SGA, reduzindo consumo de CPU com gerenciamento de páginas e
#  garantindo alocação determinística da memória compartilhada.
#
# ==============================================================================
#  FUNCIONALIDADES PRINCIPAIS
#  --------------------------
#  [1] Três métodos de cálculo:
#        1.1 Baseado na SGA do Oracle em execução (via ipcs -m)  ← MOS 401749.1
#        1.2 Baseado em percentual da RAM total (padrão: 60%)
#        1.3 Baseado em SGA informada manualmente (em GB)
#
#  [2] Margem de seguranca de 0,5% com teto inteiro
#
#  [3] Configuração persistente de kernel em /etc/sysctl.d/99-hugepages.conf:
#        • vm.nr_hugepages
#        • vm.hugetlb_shm_group  (GID do grupo oinstall)
#        • vm.swappiness
#        • vm.vfs_cache_pressure
#        • vm.min_free_kbytes
#
#  [4] Configuração de /etc/security/limits.conf:
#        • memlock em KB (correto) ou unlimited (Exadata)
#        • nproc, nofile, fsize para oracle e grid
#
#  [5] Desativação de Transparent HugePages (THP):
#        • Runtime (/sys/kernel/mm/transparent_hugepage)
#        • Persistente via /etc/rc.d/rc.local + rc-local.service
#        • PRESERVADO em Exadata 25.1+ (madvise é o padrão recomendado)
#
#  [6] Backup automático e versionado:
#        • SPFILE (via PFILE + RMAN quando disponível)
#        • Arquivos gerenciados, journal e estado runtime (nao altera sysctl.conf)
#
#  [7] Detecção de ambiente:
#        • Distribuição e versão do kernel
#        • Exadata (Oracle System Software, DBMachine, /opt/oracle.SupportTools)
#        • AMM ativo (incompatível — alerta)
#        • shmmax / shmall vs. tamanho da SGA
#
#  [8] Modo --dry-run para simulação sem alterações
#
#  [9] Verificação pós-aplicação e orientações para o Oracle Database:
#        • USE_LARGE_PAGES=ONLY
#        • SGA_MAX_SIZE / SGA_TARGET / PGA_AGGREGATE_TARGET / PGA_AGGREGATE_LIMIT
#        • Validação no alert log (Supported system pagesize)
#
#  [10] Tratamento específico para Exadata:
#        • memlock = unlimited
#        • Dimensionamento pela SOMA das SGAs de todos os bancos
#        • THP em madvise preservado (System Software 25.1+)
#        • Alerta sobre DBRU 19.27+ exigir USE_LARGE_PAGES=ONLY
#
# ==============================================================================
#  COMPATIBILIDADE
#  ---------------
#  Sistemas Operacionais:
#    • Oracle Linux 7, 8, 9 (UEK e RHCK)
#    • Red Hat Enterprise Linux 7, 8, 9
#    • Rocky Linux 8, 9
#    • AlmaLinux 8, 9
#
#  Kernels testados:
#    • 3.10.x  (OL7 / RHEL7)
#    • 4.14.x  (OL8 / RHEL8)
#    • 4.18.x  (OL8 / RHEL8)
#    • 5.4.x   (OL8 UEK)
#    • 5.14.x  (OL9 / RHEL9)
#    • 5.15.x  (OL9 UEK7)
#
#  Hardware:
#    • x86_64 (Intel/AMD)
#    • ARM64 (Oracle Linux 8+)
#    • Exadata X6 a X11 / X10M
#
#  Bancos de dados suportados:
#    • Oracle Database 11g R2 (11.2.0.4) e superiores
#    • Oracle Database 12c R1/R2 (12.1 / 12.2)
#    • Oracle Database 18c / 19c / 21c / 23ai
#    • Grid Infrastructure (ASM) 11.2+
#
# ==============================================================================
#  PRÉ-REQUISITOS
#  --------------
#  • Execução como usuário root (UID 0)
#  • Bash 4.2 ou superior
#  • Utilitários: awk, sed, grep, cut, ipcs, free, sysctl, systemctl
#  • Para backup via RMAN: variável ORACLE_HOME e ORACLE_SID definidas para
#    o usuário oracle, ou banco em execução detectável via ps
#  • Grupo oinstall existente (preferencialmente)
#  • Oracle Database em execução (recomendado, para cálculo preciso)
#  • AMM (MEMORY_TARGET) desabilitado — migrar para ASMM antes da execução
#  • Janela de manutenção com reboot planejado
#
# ==============================================================================
#  USO
#  ---
#    chmod +x hugepages_setup.sh
#
#    ./hugepages_setup.sh                  # Execução interativa (recomendado)
#    ./hugepages_setup.sh --dry-run        # Simulação sem aplicar alterações
#    ./hugepages_setup.sh --help           # Ajuda
#
# ==============================================================================
#  ARQUIVOS MODIFICADOS
#  --------------------
#    /etc/sysctl.d/99-hugepages.conf
#    /etc/security/limits.conf
#    /etc/rc.d/rc.local                    (apenas Linux padrão)
#    /etc/systemd/system/rc-local.service  (apenas Linux padrão)
#
# ==============================================================================
#  DIRETÓRIOS DE BACKUP
#  --------------------
#    /root/hugepages_backup_YYYYMMDD_HHMMSS/
#    /root/spfile_backup_YYYYMMDD_HHMMSS/
#
# ==============================================================================
#  CÓDIGOS DE SAÍDA
#  ----------------
#    0  Sucesso (configuração aplicada ou dry-run concluído)
#    1  Erro genérico (usuário não root, argumento inválido, HugePages
#       não suportado, método de cálculo inválido)
#    2  Erro de cálculo (alocação excede RAM total, nenhum segmento SHM
#       detectado no método 1, valor inválido informado)
#    3  Erro de I/O (falha ao criar backup, falha ao escrever arquivos
#       de configuração)
#    4  Identidade Oracle invalida; backup indisponivel apenas gera aviso
#
# ==============================================================================
#  EXEMPLOS DE SAÍDA ESPERADA
#  --------------------------
#    # Após execução e reboot, verifique:
#    $ grep Huge /proc/meminfo
#    HugePages_Total:    4631
#    HugePages_Free:       32
#    HugePages_Rsvd:       11
#    Hugepagesize:       2048 kB
#    Hugetlb:         9484288 kB
#
#    $ cat /sys/kernel/mm/transparent_hugepage/enabled
#    always madvise [never]                # Linux padrão
#    [always] madvise never                # Exadata 25.1+ (preservado)
#
# ==============================================================================
#  CHANGELOG
#  ---------
# v1.1.1 - CORRECOES:
# FIX v1.1.1: R1/R2/R7 - ambiente Oracle explicito, ps portavel e AMM sem heuristica df.
# FIX v1.1.1: R3/R4/R10 - backup restrito, escrita atomica, rollback e falhas verificadas.
# FIX v1.1.1: R5/R6 - soma por segmento e margem inteira com teto.
# FIX v1.1.1: T3/T6-T10/T16/T18/T19 - dry-run puro, validacao e idempotencia.
# IMPROVE v1.1.1: R9/R11 - CLI nao interativa, leitura limitada e reboot via systemd.
# IMPROVE v1.1.1: R8/R12 - dependencias opcionais e preservacao THP Exadata documentadas.
#    v1.1.0 (2025-03-17)
#      • Adicionado backup automatizado de SPFILE (PFILE + RMAN)
#      • Adicionada detecção e tratamento específico para Oracle Exadata
#      • memlock definido como 'unlimited' em Exadata
#      • Dimensionamento pela soma das SGAs de todos os bancos em Exadata
#      • THP (madvise) preservado em Exadata System Software 25.1+
#      • Validação de shmmax / shmall contra o tamanho da SGA
#      • Historico v1.1.0: heuristica /dev/shm (removida na v1.1.1)
#      • Modo --dry-run
#      • Backup expandido (/etc/default/grub incluído)
#      • Cálculo de min_free_kbytes proporcional à RAM
#
#    v1.0.0 (2025-03-16)
#      • Versão inicial consolidada a partir de:
#          - Guia Red Hat 9.5 + Oracle 19c
#          - MOS Doc ID 401749.1
#          - Scripts auxiliares de cálculo (% RAM e limits.conf)
#
# ==============================================================================
#  REFERÊNCIAS BIBLIOGRÁFICAS
#  --------------------------
#    [1] My Oracle Support — Doc ID 401749.1
#        "HugePages on Oracle Linux"
#    [2] My Oracle Support — Doc ID 749851.1
#        "AMM and HugePages incompatibility"
#    [3] My Oracle Support — Doc ID 361468.1
#        "HugePages on Linux: What It Is... and What It Is Not..."
#    [4] Oracle Exadata Database Machine — System Software 24.x / 25.x
#        Documentation, "HugePages Configuration Guidelines"
#    [5] Oracle Database 19c / 23ai — Linux Installation Guide
#        "Configuring HugePages for Oracle Database"
#    [6] Red Hat Enterprise Linux 9 — Performance Tuning Guide
#        "Configuring Transparent Huge Pages"
#    [7] Linux Kernel Documentation — hugetlbpage.txt
#    [8] Oracle Best Practices — "Oracle Database 19c on Oracle Linux 9"
#
# ==============================================================================
#  AVISO LEGAL
#  -----------
#  ESTE SCRIPT É FORNECIDO "COMO ESTÁ", SEM GARANTIA DE QUALQUER TIPO,
#  EXPRESSA OU IMPLÍCITA. O USUÁRIO É O ÚNICO RESPONSÁVEL POR VALIDAR
#  AS ALTERAÇÕES EM AMBIENTE DE HOMOLOGAÇÃO ANTES DE APLICÁ-LAS EM
#  PRODUÇÃO. SEMPRE EXECUTE COM --dry-run PRIMEIRO E TENHA UM PLANO DE
#  ROLLBACK BASEADO NOS BACKUPS GERADOS AUTOMATICAMENTE.
#
# ==============================================================================

# FIX v1.1.1: nao usar set -e; falhas opcionais sao tratadas explicitamente.
set -uo pipefail
umask 077
VERSION="1.1.1"
SCRIPT_NAME="$(basename "$0")"
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'
log() { printf '%b[INFO]%b    %s\n' "$GREEN" "$NC" "$*"; }
warn() { printf '%b[AVISO]%b   %s\n' "$YELLOW" "$NC" "$*"; }
error() { printf '%b[ERRO]%b    %s\n' "$RED" "$NC" "$*" >&2; }
success() { printf '%b[OK]%b      %s\n' "$GREEN" "$NC" "$*"; }
header() { printf '\n%b════════════════════════════════════════════════════════════════%b\n  %s\n\n' "$BLUE" "$NC" "$*"; }
subsection() { printf '\n%b─── %s ───%b\n' "$CYAN" "$*" "$NC"; }
die() {
	local status=$1; shift
	error "$*"; exit "$status"
}
usage() {
	cat <<EOF
Uso: $SCRIPT_NAME [OPÇÕES]
  -n, --dry-run       Simula, sem criar arquivos ou executar Oracle/sysctl/systemctl
  -h, --help          Exibe esta ajuda
  --method 1|2|3     Metodo de calculo (ou selecao interativa)
  --percent 1..100   Percentual inteiro da RAM (metodo 2)
  --sga-gb N         SGA consolidada, GB inteiros positivos (metodo 3)
  -y, --yes          Confirma aplicar; nunca autoriza reboot automatico
  --non-interactive Exige metodo e parametros; nao faz perguntas
EOF
}
# IMPROVE v1.1.1: automatizacao sem read bloqueado; EOF/timeout sao erros claros.
DRY_RUN=false
ASSUME_YES=false
NON_INTERACTIVE=false
METHOD=''
PERCENT=''
SGA_GB=''
ORACLE_SID=${ORACLE_SID:-}
ORACLE_HOME=${ORACLE_HOME:-}
while (($#)); do
	case "$1" in
	-n | --dry-run) DRY_RUN=true ;;
	-h | --help)
		usage; exit 0
		;;
	-y | --yes) ASSUME_YES=true ;;
	--non-interactive) NON_INTERACTIVE=true ;;
	--method | --percent | --sga-gb)
		(($# >= 2)) || die 1 "Falta valor para $1."
		case "$1" in
		--method) METHOD=$2 ;;
		--percent) PERCENT=$2 ;;
		--sga-gb) SGA_GB=$2 ;;
		esac
		shift
		;;
	*)
		error "Opção desconhecida: $1"
		usage; exit 1
		;;
	esac
	shift
done
[[ $(id -u) == 0 ]] || die 1 "Execute como root."
# IMPROVE v1.1.1: checar versao antes de usar arrays/printf -v.
((BASH_VERSINFO[0] > 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] >= 2))) || die 1 "Bash 4.2 ou superior requerido."
for cmd in awk sed grep uname ps sort date mkdir mktemp cp mv chmod rm rmdir dirname cat; do
	command -v "$cmd" >/dev/null 2>&1 || die 1 "Dependencia obrigatoria ausente: $cmd."
done
if ! $DRY_RUN; then
	command -v sysctl >/dev/null 2>&1 || die 1 "sysctl ausente; nenhuma alteracao aplicada."
fi
ask() {
	local name=$1 prompt=$2
	$NON_INTERACTIVE && die 2 "Parametro obrigatorio ausente: $name (modo nao interativo)."
	read -r -t 60 -p "$prompt" "${name?}" || die 2 "Entrada ausente ou timeout de 60s: $name."
}
uint() { [[ $1 =~ ^[0-9]+$ && ${#1} -le 12 ]]; }
THP_ENABLED="/sys/kernel/mm/transparent_hugepage/enabled"
THP_DEFRAG="/sys/kernel/mm/transparent_hugepage/defrag"
SYSCTL_FILE="/etc/sysctl.d/99-hugepages.conf"
LIMITS_FILE="/etc/security/limits.conf"
RC_LOCAL="/etc/rc.d/rc.local"
SERVICE_FILE="/etc/systemd/system/rc-local.service"
BACKUP_DIR=''
SPFILE_BACKUP_DIR='nao solicitado'
LOCK_DIR="/run/hugepages_setup.lock"
TX_ACTIVE=false
RUNTIME_STARTED=false
LOCK_HELD=false
SERVICE_ENABLED=false
TARGETS=()
EXISTED=()
TEMP_FILES=()
OLD_KEYS=()
OLD_VALUES=()
OLD_THP=''
OLD_DEFRAG=''

# FIX v1.1.1: journal + backup antes de qualquer troca; rollback em EXIT/INT/TERM.
# SIGKILL, falta de energia e falha de disco exigem recuperacao pelo journal.
cleanup() {
	local status=$? i target failed=false
	trap - EXIT INT TERM
	if $TX_ACTIVE; then
		warn "Aplicacao interrompida; restaurando configuracoes e runtime."
		for ((i = 0; i < ${#TARGETS[@]}; i++)); do
			target=${TARGETS[i]}
			if [[ ${EXISTED[i]} == yes ]]; then
				cp -p -- "$BACKUP_DIR/original.$i" "$target" || failed=true
			else
				rm -f -- "$target" || failed=true
			fi
		done
		if $RUNTIME_STARTED; then
			for ((i = 0; i < ${#OLD_KEYS[@]}; i++)); do
				sysctl -w "${OLD_KEYS[i]}=${OLD_VALUES[i]}" >/dev/null 2>&1 || failed=true
			done
			if [[ -n $OLD_THP ]]; then printf '%s\n' "$OLD_THP" >"$THP_ENABLED" || failed=true; fi
			if [[ -n $OLD_DEFRAG ]]; then printf '%s\n' "$OLD_DEFRAG" >"$THP_DEFRAG" || failed=true; fi
		fi
		if $SERVICE_ENABLED; then systemctl disable rc-local >/dev/null 2>&1 || failed=true; fi
		if command -v systemctl >/dev/null 2>&1; then systemctl daemon-reload >/dev/null 2>&1 || failed=true; fi
		if $failed; then
			printf '%s\n' RECOVERY_REQUIRED >"$BACKUP_DIR/STATUS"
			error "Rollback incompleto. Recuperacao manual obrigatoria: $BACKUP_DIR."
		else
			printf '%s\n' ROLLED_BACK >"$BACKUP_DIR/STATUS"
			warn "Rollback concluido; backups preservados em $BACKUP_DIR."
		fi
		((status != 0)) || status=3
	fi
	for target in "${TEMP_FILES[@]-}"; do [[ -n $target ]] && rm -f -- "$target" || :; done
	if $LOCK_HELD; then rmdir -- "$LOCK_DIR" || warn "Nao foi possivel remover lock $LOCK_DIR."; fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
atomic_write() {
	local target=$1 content=$2 tmp
	[[ ! -L $target && (! -e $target || -f $target) ]] || die 3 "Destino inseguro: $target."
	tmp=$(mktemp "$(dirname "$target")/.hugepages.XXXXXX") || die 3 "Falha staging: $target."
	TEMP_FILES+=("$tmp")
	if [[ -f $target ]]; then
		cp -p -- "$target" "$tmp" || die 3 "Falha metadados: $target."
	else
		chmod 0644 "$tmp" || die 3 "Falha permissoes: $target."
	fi
	printf '%s\n' "$content" >"$tmp" || die 3 "Falha escrita: $target."
	mv -f -- "$tmp" "$target" || die 3 "Falha substituicao: $target."
	if command -v restorecon >/dev/null 2>&1; then
		restorecon "$target" >/dev/null 2>&1 || die 3 "Falha SELinux: $target."
	fi
}
active_policy() { sed -n 's/.*\[\([^]]*\)\].*/\1/p' "$1" 2>/dev/null; }

$DRY_RUN && warn "MODO DRY-RUN — nenhuma alteração será aplicada."
header "Configuração de HugePages para Oracle Database v${VERSION}"

#================================================================================
# 1. DETECÇÃO DO AMBIENTE
#================================================================================
subsection "1. Detecção do ambiente"
[[ -f /etc/os-release ]] && . /etc/os-release && OS_NAME="${PRETTY_NAME:-Desconhecido}" || OS_NAME="Desconhecido"
KERNEL_FULL=$(uname -r)
HPG_SZ_KB=$(awk '/Hugepagesize/{print $2}' /proc/meminfo)
[[ -z "$HPG_SZ_KB" ]] && {
	error "HugePages não suportado."; exit 1
}

# FIX v1.1.1: /proc evita free localizado e arredondamento prematuro.
TOTAL_MEM_KB=$(awk '/^MemTotal:/{print $2; exit}' /proc/meminfo)
uint "$HPG_SZ_KB" && uint "$TOTAL_MEM_KB" || die 2 "Memoria ou Hugepagesize invalido."
HPG_SZ_KB=$((10#$HPG_SZ_KB))
TOTAL_MEM_KB=$((10#$TOTAL_MEM_KB))
((HPG_SZ_KB > 0 && TOTAL_MEM_KB > 0)) || die 2 "Memoria ou Hugepagesize nulo."
TOTAL_MEM_MB=$((TOTAL_MEM_KB / 1024))

log "Sistema : $OS_NAME"
log "Kernel  : $KERNEL_FULL"
log "HugePage: ${HPG_SZ_KB} KB"
log "RAM     : ${TOTAL_MEM_MB} MB"

# --- Detecção de Exadata
IS_EXADATA=false
if [[ -f /etc/oracle-release ]] && grep -qi "exadata" /etc/oracle-release 2>/dev/null; then
	IS_EXADATA=true
elif [[ -d /opt/oracle.SupportTools ]] && [[ -f /opt/oracle.SupportTools/onecommand/onecommand.params ]]; then
	IS_EXADATA=true
# FIX v1.1.1: dmidecode opcional; grep sem -q evita SIGPIPE sob pipefail.
elif command -v dmidecode >/dev/null 2>&1 && dmidecode -s system-product-name 2>/dev/null | grep -i "exadata" >/dev/null; then
	IS_EXADATA=true
fi

if $IS_EXADATA; then
	success "Plataforma EXADATA detectada."
	log "Aplicando recomendações específicas para Exadata."
fi

# FIX v1.1.1: /dev/shm nao prova AMM. Detectar arquivos Oracle so gera aviso.
if compgen -G '/dev/shm/ora_*' >/dev/null; then
	warn "Arquivos Oracle em /dev/shm: possivel AMM; confirme MEMORY_TARGET/MEMORY_MAX_TARGET por instancia."
else
	log "AMM nao verificado por SQL; confirme parametros de memoria antes de aplicar."
fi

# FIX v1.1.1: getent opcional, com fallback para grupo local.
OINSTALL_GID=''
if command -v getent >/dev/null 2>&1; then
	GROUP_ENTRY=$(getent group oinstall 2>/dev/null || :)
	OINSTALL_GID=$(printf '%s\n' "$GROUP_ENTRY" | awk -F: '$1=="oinstall" {print $3; exit}')
fi
if [[ -z $OINSTALL_GID && -r /etc/group ]]; then
	OINSTALL_GID=$(awk -F: '$1=="oinstall" {print $3; exit}' /etc/group)
fi
if [[ $OINSTALL_GID =~ ^[0-9]+$ ]]; then
	log "GID oinstall: $OINSTALL_GID"
else
	OINSTALL_GID=''
	warn "Grupo oinstall nao encontrado; hugetlb_shm_group nao sera alterado."
fi

#================================================================================
# 2. BACKUP DO SPFILE (NOVO)
#================================================================================
header "2. Backup do SPFILE"

# FIX v1.1.1 R1/R2: nenhum backup ou diretorio antes de confirmar; ps sem PCRE.
if ! PROCESS_LIST=$(ps -eo user=,args= 2>/dev/null); then
	PROCESS_LIST=''
	warn "Falha ao consultar processos Oracle."
fi
DETECTED_DATABASES=$(printf '%s\n' "$PROCESS_LIST" | awk '
  { for(i=2;i<=NF;i++) if($i ~ /^ora_pmon_[A-Za-z0-9_#+-]+$/) {
    sid=$i; sub(/^ora_pmon_/,"",sid); print $1, sid
  }}' | sort -u)
if [[ -n $ORACLE_SID ]]; then
	[[ $ORACLE_SID =~ ^[A-Za-z0-9_#+-]+$ ]] || die 4 "ORACLE_SID invalido."
	ORACLE_USER=$(printf '%s\n' "$DETECTED_DATABASES" | awk -v sid="$ORACLE_SID" '$2==sid {print $1; exit}')
	DETECTED_DATABASES="${ORACLE_USER:-oracle} $ORACLE_SID"
fi
if [[ -z $DETECTED_DATABASES ]]; then
	warn "Nenhum banco em execucao detectado. Pulando backup do SPFILE."
	warn "Recomenda-se criar um PFILE manualmente: CREATE PFILE FROM SPFILE;"
fi
backup_spfiles() {
	local user sid home uidgid dir command_text prefix piece backup_found
	while read -r user sid; do
		[[ -n $user && -n $sid ]] || continue
		[[ $user =~ ^[A-Za-z_][A-Za-z0-9_-]*$ && $sid =~ ^[A-Za-z0-9_#+-]+$ ]] || {
			warn "Identidade Oracle invalida; backup ignorado."; continue
		}
		if $DRY_RUN; then
			log "[DRY-RUN] Criaria PFILE e tentaria backup RMAN de $sid como $user."
			continue
		fi
		if ! command -v su >/dev/null 2>&1 || ! command -v chown >/dev/null 2>&1; then
			warn "su/chown ausente; backup Oracle nao realizado para $sid."; continue
		fi
		uidgid=$(id -u "$user" 2>/dev/null) || {
			warn "Usuario $user ausente; backup ignorado."; continue
		}
		home=''
		if [[ -r /etc/oratab ]]; then
			home=$(awk -F: -v sid="$sid" '$1==sid {print $2; exit}' /etc/oratab)
		fi
		home=${home:-$ORACLE_HOME}
		if [[ -z $home || $home != /* || ! -x $home/bin/sqlplus ]]; then
			warn "ORACLE_HOME/SQLPlus nao localizado para $sid; backup nao realizado."; continue
		fi
		# PFILE e RMAN sao gravados pelo owner Oracle; /root nao e atravessavel.
		dir=$(mktemp -d /var/tmp/hugepages_spfile.XXXXXX) || die 3 "Falha diretorio SPFILE."
		chmod 0700 "$dir" && chown "$uidgid" "$dir" || die 3 "Falha permissoes SPFILE."
		SPFILE_BACKUP_DIR=$dir
		printf '%s\n' "$user $sid $dir" >>"$BACKUP_DIR/SPFILE_LOCATIONS" || die 3 "Falha manifesto SPFILE."
		printf -v prefix 'export ORACLE_SID=%q ORACLE_HOME=%q; export PATH="$ORACLE_HOME/bin:$PATH"; umask 077; ' "$sid" "$home"
		# FIX v1.1.1 R1: exports escapados; SQL gerado sem variaveis dependentes do login.
		command_text="${prefix}"'"$ORACLE_HOME/bin/sqlplus" -s / as sysdba'" <<SQLEOF
WHENEVER OSERROR EXIT FAILURE
WHENEVER SQLERROR EXIT FAILURE
CREATE PFILE='$dir/pfile_$sid.ora' FROM SPFILE;
EXIT SUCCESS;
SQLEOF"
		if su - "$user" -s /bin/bash -c "$command_text" >/dev/null 2>&1 && [[ -s $dir/pfile_$sid.ora ]]; then
			success "PFILE de $sid criado em $dir."
		else
			warn "Nao foi possivel criar PFILE para $sid; valide SPFILE e instancia."
		fi
		command_text="${prefix}"'"$ORACLE_HOME/bin/rman" target /'" <<RMANEOF
BACKUP SPFILE FORMAT '$dir/spfile_${sid}_%U.bak';
EXIT;
RMANEOF"
		backup_found=false
		if [[ -x $home/bin/rman ]] && su - "$user" -s /bin/bash -c "$command_text" >/dev/null 2>&1; then
			for piece in "$dir"/spfile_"$sid"_*.bak; do
				if [[ -s $piece ]]; then
					backup_found=true; break
				fi
			done
		fi
		if $backup_found; then
			success "RMAN de $sid concluido; confira as pecas em $dir."
		else
			warn "RMAN indisponivel ou falhou para $sid; nao presumir backup concluido."
		fi
	done <<<"$DETECTED_DATABASES"
}

#================================================================================
# 3. CÁLCULO DE HUGEPAGES
#================================================================================
header "3. Método de cálculo de HugePages"

echo "  1) Baseado na SGA do Oracle em execução (MOS 401749.1)"
echo "  2) Baseado em % da RAM total"
echo "  3) Baseado em SGA manual (GB)"
if $IS_EXADATA; then
	echo "  [Exadata] O cálculo somará a SGA de TODOS os bancos em execução."
fi
[[ -n $METHOD ]] || ask METHOD "Selecione o metodo [1-3]: "
METHOD=${METHOD:-1}

if [[ "$METHOD" == "1" || "$METHOD" == "3" ]] && $IS_EXADATA; then
	warn "Em Exadata, o método 1 (por segmento SHM) já soma todos os bancos."
	warn "O método 3 (SGA manual) deve ser usado com cautela em ambientes consolidados."
fi

case "$METHOD" in
1)
	command -v ipcs >/dev/null 2>&1 || die 1 "ipcs ausente; metodo 1 indisponivel."
	IPCS_OUTPUT=$(ipcs -m 2>/dev/null) || die 2 "Falha ao consultar segmentos SHM."
	TOTAL_SEG_BYTES=0
	NUM_SEG=0
	HUGE_PAGES_RAW=1
	# FIX v1.1.1 R5: MOS soma floor(segmento/pagina)+1 por segmento, mais 1 inicial.
	while read -r seg_bytes; do
		[[ -n $seg_bytes ]] || continue
		[[ $seg_bytes =~ ^[0-9]+$ && ${#seg_bytes} -le 15 ]] || die 2 "Tamanho SHM invalido ou excessivo."
		seg_bytes=$((10#$seg_bytes))
		((seg_bytes <= TOTAL_MEM_KB * 1024)) || die 2 "Segmento SHM excede RAM total."
		min_pg=$((seg_bytes / (HPG_SZ_KB * 1024)))
		if ((min_pg > 0)); then
			# FIX v1.1.1 T8: validar soma antes da adicao, impedindo overflow/overcommit.
			((TOTAL_SEG_BYTES <= TOTAL_MEM_KB * 1024 - seg_bytes)) || die 2 "Soma SHM excede RAM total."
			TOTAL_SEG_BYTES=$((TOTAL_SEG_BYTES + seg_bytes))
			NUM_SEG=$((NUM_SEG + 1))
			HUGE_PAGES_RAW=$((HUGE_PAGES_RAW + min_pg + 1))
		fi
	done < <(printf '%s\n' "$IPCS_OUTPUT" | awk '$1 ~ /^0x/ && $5 ~ /^[0-9]+$/ {print $5}')
	((NUM_SEG > 0)) || die 2 "Nenhum segmento SHM encontrado."
	warn "Metodo 1 inclui TODOS os segmentos SHM significativos, inclusive nao Oracle."
	log "Segmentos SHM: $NUM_SEG (~$((TOTAL_SEG_BYTES / 1024 / 1024)) MB)"
	;;
2)
	[[ -n $PERCENT ]] || ask PERCENT "Percentual da RAM para HugePages (padrao 60): "
	PERCENT=${PERCENT:-60}
	# FIX v1.1.1 T6: validar antes de avaliar aritmetica (tambem impede injecao).
	uint "$PERCENT" || die 2 "Percentual deve ser inteiro entre 1 e 100."
	PERCENT=$((10#$PERCENT))
	((PERCENT >= 1 && PERCENT <= 100)) || die 2 "Percentual deve estar entre 1 e 100."
	SGA_BYTES=$((TOTAL_MEM_KB * 1024 * PERCENT / 100))
	HUGE_PAGES_RAW=$((SGA_BYTES / (HPG_SZ_KB * 1024)))
	;;
3)
	[[ -n $SGA_GB ]] || ask SGA_GB "Tamanho da SGA em GB (total consolidado): "
	SGA_GB=${SGA_GB:-9}
	# FIX v1.1.1 T7/T8: GB inteiros positivos, limite antes da multiplicacao.
	uint "$SGA_GB" || die 2 "SGA deve ser GB inteiros positivos."
	SGA_GB=$((10#$SGA_GB))
	((SGA_GB > 0 && SGA_GB <= TOTAL_MEM_KB / 1048576)) || die 2 "SGA invalida ou excede RAM total."
	HUGE_PAGES_RAW=$((SGA_GB * 1048576 / HPG_SZ_KB))
	;;
*)
	error "Método inválido."; exit 1
	;;
esac

# FIX v1.1.1 R6: ceil exato de p*1.005, sem ponto flutuante.
HUGE_PAGES=$(((HUGE_PAGES_RAW * 1005 + 999) / 1000))
((HUGE_PAGES > 0 && HUGE_PAGES <= TOTAL_MEM_KB / HPG_SZ_KB)) || die 2 "Alocacao com margem excede RAM total ou e nula."
ALLOCATED_MB=$((HUGE_PAGES * HPG_SZ_KB / 1024))
FREE_AFTER=$((TOTAL_MEM_MB - ALLOCATED_MB))

if ((ALLOCATED_MB > TOTAL_MEM_MB)); then
	error "Alocação (${ALLOCATED_MB} MB) excede RAM total (${TOTAL_MEM_MB} MB)."; exit 2
fi

#================================================================================
# 4. RESUMO E CONFIRMAÇÃO
#================================================================================
header "4. Resumo"
echo "  Plataforma        : $([[ $IS_EXADATA == true ]] && echo "Exadata" || echo "Linux padrão")"
echo "  Páginas (c/ margem): ${HUGE_PAGES}"
echo "  Memória p/ HugePages: ${ALLOCATED_MB} MB"
echo "  Restante p/ SO     : ${FREE_AFTER} MB"
[[ -n "$OINSTALL_GID" ]] && echo "  GID oinstall       : ${OINSTALL_GID}"
if ! $DRY_RUN && ! $ASSUME_YES; then
	ask CONFIRM "Prosseguir? (Y/N): "
	[[ $CONFIRM =~ ^[Yy]$ ]] || {
		warn "Abortado."; exit 0
	}
fi

#================================================================================
# 5. BACKUP DAS CONFIGURAÇÕES ATUAIS (já existia, mantido e expandido)
#================================================================================
# FIX v1.1.1 T3/R3: nenhum mkdir/cp em dry-run; backups unicos e privados.
if ! $DRY_RUN; then
	mkdir "$LOCK_DIR" 2>/dev/null || die 3 "Lock existente: $LOCK_DIR; confira outra execucao/journal antes de remover."
	LOCK_HELD=true
	BACKUP_DIR=$(mktemp -d /root/hugepages_backup_XXXXXXXX) || die 3 "Falha ao criar backup."
	TARGETS=("$SYSCTL_FILE" "$LIMITS_FILE")
	if ! $IS_EXADATA; then TARGETS+=("$RC_LOCAL" "$SERVICE_FILE"); fi
	for ((i = 0; i < ${#TARGETS[@]}; i++)); do
		f=${TARGETS[i]}
		[[ -d $(dirname "$f") && ! -L $f && (! -e $f || -f $f) ]] || die 3 "Destino inseguro ou diretorio ausente: $f."
		if [[ -f $f ]]; then
			cp -p -- "$f" "$BACKUP_DIR/original.$i" || die 3 "Falha no backup de $f."
			EXISTED+=(yes)
		else EXISTED+=(no); fi
		printf '%s\t%s\t%s\n' "$i" "${EXISTED[i]}" "$f" >>"$BACKUP_DIR/MANIFEST" || die 3 "Falha no manifesto."
	done
	for key in vm.nr_hugepages vm.swappiness vm.vfs_cache_pressure vm.min_free_kbytes; do
		value=$(sysctl -n "$key" 2>/dev/null) || die 3 "Falha ao ler estado de $key."
		[[ $value =~ ^[0-9]+$ ]] || die 3 "Estado sysctl invalido: $key."
		OLD_KEYS+=("$key")
		OLD_VALUES+=("$value")
	done
	if [[ -n $OINSTALL_GID ]]; then
		value=$(sysctl -n vm.hugetlb_shm_group 2>/dev/null) || die 3 "Falha ao ler hugetlb_shm_group."
		[[ $value =~ ^[0-9]+$ ]] || die 3 "Estado hugetlb_shm_group invalido."
		OLD_KEYS+=(vm.hugetlb_shm_group)
		OLD_VALUES+=("$value")
	fi
	for ((i = 0; i < ${#OLD_KEYS[@]}; i++)); do
		printf '%s = %s\n' "${OLD_KEYS[i]}" "${OLD_VALUES[i]}" >>"$BACKUP_DIR/runtime.sysctl" || die 3 "Falha snapshot runtime."
	done
	if ! $IS_EXADATA; then
		OLD_THP=$(active_policy "$THP_ENABLED")
		OLD_DEFRAG=$(active_policy "$THP_DEFRAG")
		printf '%s\n%s\n' "$OLD_THP" "$OLD_DEFRAG" >"$BACKUP_DIR/runtime.thp" || die 3 "Falha snapshot THP."
	fi
	printf '%s\n' PREPARED >"$BACKUP_DIR/STATUS" || die 3 "Falha journal."
	success "Backup de configuracoes em: $BACKUP_DIR"
fi
backup_spfiles

#================================================================================
# 6. SYSCTL.D
#================================================================================
MIN_FREE_KB=$((TOTAL_MEM_KB * 125 / 1000))
((MIN_FREE_KB > 2097152)) && MIN_FREE_KB=2097152
((MIN_FREE_KB < 262144)) && MIN_FREE_KB=262144

SYSCTL_CONTENT="# HugePages — gerado por $SCRIPT_NAME v$VERSION
vm.nr_hugepages = ${HUGE_PAGES}
"
[[ -n "$OINSTALL_GID" ]] && SYSCTL_CONTENT+="vm.hugetlb_shm_group = ${OINSTALL_GID}
"
SYSCTL_CONTENT+="
vm.swappiness = 2
vm.vfs_cache_pressure = 150
vm.min_free_kbytes = ${MIN_FREE_KB}
"

if $DRY_RUN; then
	echo "[DRY-RUN] $SYSCTL_FILE:"
	printf '%s\n' "$SYSCTL_CONTENT"
else
	# FIX v1.1.1 R4/T18: transacao antes da primeira alteracao; nao usar --system.
	TX_ACTIVE=true
	atomic_write "$SYSCTL_FILE" "$SYSCTL_CONTENT"
	RUNTIME_STARTED=true
	sysctl -p "$SYSCTL_FILE" >/dev/null 2>&1 || die 3 "Falha sysctl; aplicacao revertida (container pode bloquear /proc/sys)."
	ACTUAL_PAGES=$(sysctl -n vm.nr_hugepages 2>/dev/null) || die 3 "Falha validacao nr_hugepages."
	if [[ $ACTUAL_PAGES != "$HUGE_PAGES" ]]; then
		warn "Reserva runtime parcial: $ACTUAL_PAGES de $HUGE_PAGES paginas; validar reboot/fragmentacao."
	fi
	success "$SYSCTL_FILE persistido; sysctl processado."

fi

#================================================================================
# 7. LIMITS.CONF (com tratamento Exadata)
#================================================================================
if $IS_EXADATA; then
	# Exadata: memlock = unlimited
	MEMLOCK_LINE="unlimited"
	log "Exadata: memlock será definido como 'unlimited'."
else
	MEMLOCK_KB=$((TOTAL_MEM_KB))
	MEMLOCK_LINE="${MEMLOCK_KB}"
fi

LIMITS_BLOCK="
# BEGIN hugepages_setup oracle-grid
oracle soft nproc 16384
oracle hard nproc 16384
oracle soft nofile 65536
oracle hard nofile 65536
oracle soft fsize unlimited
oracle hard fsize unlimited
oracle soft memlock ${MEMLOCK_LINE}
oracle hard memlock ${MEMLOCK_LINE}
grid soft nproc 16384
grid hard nproc 16384
grid soft nofile 65536
grid hard nofile 65536
grid soft fsize unlimited
grid hard fsize unlimited
grid soft memlock ${MEMLOCK_LINE}
grid hard memlock ${MEMLOCK_LINE}
# END hugepages_setup oracle-grid
"

if $DRY_RUN; then
	echo "[DRY-RUN] $LIMITS_FILE:"
	printf '%s\n' "$LIMITS_BLOCK"
else
	# FIX v1.1.1 R3/T9: preserva outros usuarios; remove bloco gerenciado e entradas antigas.
	LIMITS_BASE=$(awk '
      /^# BEGIN hugepages_setup oracle-grid$/ {managed=1; next}
      /^# END hugepages_setup oracle-grid$/ {managed=0; next}
      managed {next}
      /^[[:space:]]*(oracle|grid)[[:space:]]+(soft|hard|-)[[:space:]]+(nproc|nofile|memlock|fsize)([[:space:]]|$)/ {next}
      /^# Oracle\/Grid — hugepages_setup.sh / {next}
      {print}' "$LIMITS_FILE") || die 3 "Falha leitura limits.conf."
	atomic_write "$LIMITS_FILE" "$LIMITS_BASE$LIMITS_BLOCK"
	success "$LIMITS_FILE atualizado (memlock=$MEMLOCK_LINE)."

fi

#================================================================================
# 8. TRANSPARENT HUGEPAGES (com tratamento Exadata)
#================================================================================
if $IS_EXADATA; then
	# Exadata 25.1+ (UEK7+) habilita THP como madvise intencionalmente.
	# Não desativar. Apenas verificar.
	CURRENT_THP=$(cat "$THP_ENABLED" 2>/dev/null || echo "n/a")
	log "Exadata: THP atual = $CURRENT_THP"
	warn "Em Exadata (System Software 25.1+), THP em 'madvise' é o padrão recomendado."
	warn "NÃO desative o THP. A configuração existente será preservada."
else
	# Linux padrão: desativar THP (runtime + persistente)
	if $DRY_RUN; then
		log "[DRY-RUN] Desativaria THP e configuraria rc.local"
	else
		# FIX v1.1.1: preservar scripts/unidades existentes e inserir bloco antes de exit 0.
		RC_BASE='#!/bin/bash'
		if [[ -f $RC_LOCAL ]]; then RC_BASE=$(cat "$RC_LOCAL") || die 3 "Falha leitura rc.local."; fi
		RC_BLOCK='# BEGIN hugepages_setup thp
if test -w /sys/kernel/mm/transparent_hugepage/enabled; then
   printf "%s\n" never > /sys/kernel/mm/transparent_hugepage/enabled
fi
if test -w /sys/kernel/mm/transparent_hugepage/defrag; then
   printf "%s\n" never > /sys/kernel/mm/transparent_hugepage/defrag
fi
# END hugepages_setup thp'
		RC_CONTENT=$(printf '%s\n' "$RC_BASE" | awk -v block="$RC_BLOCK" '
          /^# BEGIN hugepages_setup thp$/ {managed=1; next}
          /^# END hugepages_setup thp$/ {managed=0; next}
          managed {next}
          /^[[:space:]]*exit[[:space:]]+0[[:space:]]*$/ && !inserted {print block; inserted=1}
          {print}
          END {if(!inserted) print block}') || die 3 "Falha preparo rc.local."
		atomic_write "$RC_LOCAL" "$RC_CONTENT"
		chmod u+x "$RC_LOCAL" || die 3 "Falha chmod rc.local."
		if [[ ! -f $SERVICE_FILE ]]; then
			SERVICE_CONTENT='[Unit]
Description=/etc/rc.d/rc.local Compatibility
ConditionFileIsExecutable=/etc/rc.d/rc.local
After=network.target

[Service]
Type=forking
ExecStart=/etc/rc.d/rc.local start
TimeoutSec=0
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target'
			atomic_write "$SERVICE_FILE" "$SERVICE_CONTENT"
		fi
		if [[ -w $THP_ENABLED ]]; then
			[[ $OLD_THP == never ]] || printf '%s\n' never >"$THP_ENABLED" || die 3 "Falha THP enabled."
		else warn "THP enabled ausente/nao gravavel; somente persistencia preparada."; fi
		if [[ -w $THP_DEFRAG ]]; then
			[[ $OLD_DEFRAG == never ]] || printf '%s\n' never >"$THP_DEFRAG" || die 3 "Falha THP defrag."
		else warn "THP defrag ausente/nao gravavel; somente persistencia preparada."; fi
		if command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
			systemctl daemon-reload >/dev/null 2>&1 || die 3 "Falha systemctl daemon-reload."
			if ! systemctl is-enabled rc-local >/dev/null 2>&1; then
				SERVICE_ENABLED=true
				systemctl enable rc-local >/dev/null 2>&1 || die 3 "Falha ao habilitar rc-local."
			fi
			# Nao executar rc.local inteiro: pode conter comandos administrativos alheios.
		else warn "systemd/systemctl indisponivel; validar ativacao de rc.local no init local."; fi
		success "THP: configuracao runtime tentada e persistencia preparada."

	fi
fi

#================================================================================
# 9. VERIFICAÇÃO E ORIENTAÇÕES ORACLE
#================================================================================
subsection "9. Estado atual de HugePages"
grep -E 'Huge|Hugetlb' /proc/meminfo | sed 's/^/  /'

header "10. Próximos passos — Oracle Database"
cat <<EOF
Execute como oracle:

  sqlplus / as sysdba
  ALTER SYSTEM SET use_large_pages = ONLY SCOPE=spfile SID='*';
  ALTER SYSTEM SET sga_max_size = <SGA_GB>G SCOPE=spfile SID='*';
  ALTER SYSTEM SET sga_target = <SGA_GB>G SCOPE=spfile SID='*';
  ALTER SYSTEM SET pga_aggregate_target = <PGA_GB>G SCOPE=spfile SID='*';
  ALTER SYSTEM SET pga_aggregate_limit = <PGA_LIMIT_GB>G SCOPE=spfile SID='*';
  SHUTDOWN IMMEDIATE;
  STARTUP;

Verifique o alert log:
  grep -A 10 'Supported system pagesize' \$ORACLE_BASE/diag/rdbms/*/*/trace/alert_*.log | tail -20
  # Esperado: ALLOCATED_PAGES ≈ EXPECTED_PAGES, ERROR(s) = NONE
EOF

if $IS_EXADATA; then
	warn "Exadata: DBRU 19.27 / 23.8 exige Large Pages para SGA; valide USE_LARGE_PAGES=ONLY/AUTO_ONLY conforme a versao."
fi

# FIX v1.1.1: marcar commit somente apos finalizar todos os arquivos/runtime.
if ! $DRY_RUN; then
	printf '%s\n' COMMITTED >"$BACKUP_DIR/STATUS" || die 3 "Falha ao finalizar journal."
	TX_ACTIVE=false
fi
header "Concluído"
printf 'Backups:\n  Configuracoes: %s\n  SPFILE/PFILE: %s\n' "${BACKUP_DIR:-nao criados (dry-run)}" "$SPFILE_BACKUP_DIR"
warn "Recomenda-se janela de manutencao para reserva total das HugePages; valide o dimensionamento."
# IMPROVE v1.1.1 R9/R11: --yes nunca reinicia; so perguntar em terminal interativo.
if ! $DRY_RUN && ! $NON_INTERACTIVE && ! $ASSUME_YES && [[ -t 0 ]]; then
	ask REBOOT_CONFIRM "Reiniciar agora? (Y/N): "
	if [[ $REBOOT_CONFIRM =~ ^[Yy]$ ]]; then
		if command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
			systemctl reboot || die 1 "Falha ao solicitar reboot."
		else
			warn "Reboot nao solicitado: execute manualmente pelo mecanismo de init local."
		fi
	fi
fi
exit 0
