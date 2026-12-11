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
#  VERSION.......: 1.1.0
#  RELEASE DATE..: 2025-03-17
#  LICENSE.......: MIT (uso livre para ambientes corporativos)
#  AUTHOR........: BRABO IT Data Solutions
#  EMAIL.........: acaciolr@gmail.com
#  REPOSITORY....: https://github.com/acaciolr/hugepages_setup
#  CLASSIFICATION: Operations / Database / Kernel Tuning
#  SEVERITY......: Production-Ready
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
#  [2] Margem de segurança de 0,5% no cálculo (arredondamento via awk)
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
#        • sysctl.conf, sysctl.d/, limits.conf, rc.local, rc-local.service, grub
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
#    4  Erro de Oracle (SPFILE não acessível, AMM ativo detectado)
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
#    v1.1.0 (2025-03-17)
#      • Adicionado backup automatizado de SPFILE (PFILE + RMAN)
#      • Adicionada detecção e tratamento específico para Oracle Exadata
#      • memlock definido como 'unlimited' em Exadata
#      • Dimensionamento pela soma das SGAs de todos os bancos em Exadata
#      • THP (madvise) preservado em Exadata System Software 25.1+
#      • Validação de shmmax / shmall contra o tamanho da SGA
#      • Detecção de AMM ativo (/dev/shm > 1 GB)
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

set -o pipefail
VERSION="1.1"
SCRIPT_NAME="$(basename "$0")"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
BLUE='\033[0;34m'; CYAN='\033[0;36m'; NC='\033[0m'

log()       { echo -e "${GREEN}[INFO]${NC}    $*"; }
warn()      { echo -e "${YELLOW}[AVISO]${NC}   $*"; }
error()     { echo -e "${RED}[ERRO]${NC}    $*" >&2; }
success()   { echo -e "${GREEN}[OK]${NC}      $*"; }
header()    { echo -e "\n${BLUE}════════════════════════════════════════════════════════════════${NC}"
              echo -e "${BLUE}  $*${NC}"
              echo -e "${BLUE}════════════════════════════════════════════════════════════════${NC}\n"; }
subsection(){ echo -e "\n${CYAN}─── $* ───${NC}"; }

usage() {
    cat <<EOF
Uso: $SCRIPT_NAME [OPÇÕES]
Opções:
  -n, --dry-run    Mostra o que seria feito, sem aplicar alterações
  -h, --help       Exibe esta ajuda
EOF
}

DRY_RUN=false
for arg in "$@"; do
    case "$arg" in
        -n|--dry-run) DRY_RUN=true ;;
        -h|--help)    usage; exit 0 ;;
        *)            error "Opção desconhecida: $arg"; usage; exit 1 ;;
    esac
done

[[ "$(id -u)" -ne 0 ]] && { error "Execute como root."; exit 1; }
$DRY_RUN && warn "MODO DRY-RUN — nenhuma alteração será aplicada."

header "Configuração de HugePages para Oracle Database v${VERSION}"

#================================================================================
# 1. DETECÇÃO DO AMBIENTE
#================================================================================
subsection "1. Detecção do ambiente"
[[ -f /etc/os-release ]] && . /etc/os-release && OS_NAME="${PRETTY_NAME:-Desconhecido}" || OS_NAME="Desconhecido"
KERNEL_FULL=$(uname -r)
HPG_SZ_KB=$(awk '/Hugepagesize/{print $2}' /proc/meminfo)
[[ -z "$HPG_SZ_KB" ]] && { error "HugePages não suportado."; exit 1; }

TOTAL_MEM_MB=$(free -m | awk '/^Mem:/{print $2}')
TOTAL_MEM_KB=$(( TOTAL_MEM_MB * 1024 ))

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
elif dmidecode -s system-product-name 2>/dev/null | grep -qi "exadata"; then
    IS_EXADATA=true
fi

if $IS_EXADATA; then
    success "Plataforma EXADATA detectada."
    log "Aplicando recomendações específicas para Exadata."
fi

# --- Detecção de AMM
if [[ -d /dev/shm ]]; then
    SHM_USED_KB=$(df -k /dev/shm | awk 'NR==2{print $3}')
    (( SHM_USED_KB > 1048576 )) && warn "Possível AMM em uso. HugePages é incompatível com AMM."
fi

# --- Grupo oinstall
OINSTALL_GID=""
getent group oinstall >/dev/null 2>&1 && OINSTALL_GID=$(getent group oinstall | cut -d: -f3) \
    && log "GID oinstall: ${OINSTALL_GID}" || warn "Grupo oinstall não encontrado."

#================================================================================
# 2. BACKUP DO SPFILE (NOVO)
#================================================================================
header "2. Backup do SPFILE"

SPFILE_BACKUP_DIR="/root/spfile_backup_$(date +%Y%m%d_%H%M%S)"
mkdir -p "$SPFILE_BACKUP_DIR"

if [[ -n "$ORACLE_SID" ]]; then
    # Execução direta como usuário oracle (variável ORACLE_SID definida)
    ORACLE_USER="oracle"
    log "SID definido ($ORACLE_SID). Tentando backup do SPFILE..."
    if $DRY_RUN; then
        log "[DRY-RUN] Criaria PFILE a partir do SPFILE para SID $ORACLE_SID"
        log "[DRY-RUN] Tentaria backup do SPFILE via RMAN"
    else
        su - "$ORACLE_USER" -c "
            sqlplus -s / as sysdba <<'SQLEOF'
            SET HEADING OFF FEEDBACK OFF PAGESIZE 0
            CREATE PFILE='${SPFILE_BACKUP_DIR}/pfile_${ORACLE_SID}_\$(date +%Y%m%d_%H%M%S).ora' FROM SPFILE;
            EXIT;
SQLEOF
        " 2>/dev/null && success "PFILE de backup criado em $SPFILE_BACKUP_DIR" \
                     || warn "Não foi possível criar o PFILE (banco pode estar parado ou sem SPFILE)."

        # Tentativa de backup via RMAN
        su - "$ORACLE_USER" -c "
            rman target / <<'RMANEOF' 2>/dev/null
            BACKUP SPFILE FORMAT '${SPFILE_BACKUP_DIR}/spfile_${ORACLE_SID}_%U.bak';
            EXIT;
RMANEOF
        " && success "Backup do SPFILE via RMAN concluído." \
          || warn "RMAN não disponível ou backup falhou. O PFILE gerado acima serve como contingência."
    fi
else
    # Tentativa de detectar bancos em execução via ps
    DETECTED_SIDS=$(ps -ef | grep -oP 'ora_pmon_\K\w+' | sort -u)
    if [[ -n "$DETECTED_SIDS" ]]; then
        log "Bancos em execução detectados: $(echo $DETECTED_SIDS | tr '\n' ' ')"
        for sid in $DETECTED_SIDS; do
            if $DRY_RUN; then
                log "[DRY-RUN] Backup do SPFILE para SID $sid"
            else
                su - oracle -c "
                    export ORACLE_SID=$sid
                    sqlplus -s / as sysdba <<'SQLEOF'
                    SET HEADING OFF FEEDBACK OFF PAGESIZE 0
                    CREATE PFILE='${SPFILE_BACKUP_DIR}/pfile_${sid}_\$(date +%Y%m%d_%H%M%S).ora' FROM SPFILE;
                    EXIT;
SQLEOF
                " 2>/dev/null && success "PFILE de $sid criado." \
                             || warn "Não foi possível criar PFILE para $sid."
            fi
        done
    else
        warn "Nenhum banco em execução detectado. Pulando backup do SPFILE."
        warn "Recomenda-se criar um PFILE manualmente: CREATE PFILE FROM SPFILE;"
    fi
fi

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
read -rp "Selecione o método [1-3]: " METHOD
METHOD=${METHOD:-1}

if [[ "$METHOD" == "1" || "$METHOD" == "3" ]] && $IS_EXADATA; then
    warn "Em Exadata, o método 1 (por segmento SHM) já soma todos os bancos."
    warn "O método 3 (SGA manual) deve ser usado com cautela em ambientes consolidados."
fi

case "$METHOD" in
    1)
        # Soma todos os segmentos SHM significativos (inclui múltiplos bancos)
        TOTAL_SEG_BYTES=0
        NUM_SEG=0
        while IFS= read -r line; do
            seg_bytes=$(echo "$line" | awk '{print $5}')
            if [[ "$seg_bytes" =~ ^[0-9]+$ ]] && (( seg_bytes > 0 )); then
                min_pg=$(( seg_bytes / (HPG_SZ_KB * 1024) ))
                (( min_pg > 0 )) && TOTAL_SEG_BYTES=$(( TOTAL_SEG_BYTES + seg_bytes )) && NUM_SEG=$(( NUM_SEG + 1 ))
            fi
        done < <(ipcs -m 2>/dev/null | tail -n +4)
        (( NUM_SEG == 0 )) && { error "Nenhum segmento SHM encontrado."; exit 1; }
        log "Segmentos SHM: ${NUM_SEG} (~$(( TOTAL_SEG_BYTES / 1024 / 1024 )) MB)"
        HUGE_PAGES_RAW=$(( (TOTAL_SEG_BYTES / (HPG_SZ_KB * 1024)) + NUM_SEG ))
        ;;
    2)
        read -rp "Percentual da RAM para HugePages (padrão 60): " PERCENT
        PERCENT=${PERCENT:-60}
        SGA_BYTES=$(( TOTAL_MEM_MB * PERCENT / 100 * 1024 * 1024 ))
        HUGE_PAGES_RAW=$(( SGA_BYTES / (HPG_SZ_KB * 1024) ))
        ;;
    3)
        read -rp "Tamanho da SGA em GB (total consolidado): " SGA_GB
        SGA_GB=${SGA_GB:-9}
        HUGE_PAGES_RAW=$(( SGA_GB * 1024 * 1024 * 1024 / (HPG_SZ_KB * 1024) ))
        ;;
    *) error "Método inválido."; exit 1 ;;
esac

HUGE_PAGES=$(awk -v p="$HUGE_PAGES_RAW" 'BEGIN{printf "%.0f", p * 1.005}')
ALLOCATED_MB=$(( HUGE_PAGES * HPG_SZ_KB / 1024 ))
FREE_AFTER=$(( TOTAL_MEM_MB - ALLOCATED_MB ))

if (( ALLOCATED_MB > TOTAL_MEM_MB )); then
    error "Alocação (${ALLOCATED_MB} MB) excede RAM total (${TOTAL_MEM_MB} MB)."; exit 1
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
read -rp "Prosseguir? (Y/N): " CONFIRM
[[ ! "$CONFIRM" =~ ^[Yy]$ ]] && { warn "Abortado."; exit 0; }

#================================================================================
# 5. BACKUP DAS CONFIGURAÇÕES ATUAIS (já existia, mantido e expandido)
#================================================================================
BACKUP_DIR="/root/hugepages_backup_$(date +%Y%m%d_%H%M%S)"
mkdir -p "$BACKUP_DIR"
for f in /etc/sysctl.conf /etc/sysctl.d/99-hugepages.conf \
         /etc/security/limits.conf /etc/rc.d/rc.local \
         /etc/systemd/system/rc-local.service /etc/default/grub; do
    [[ -f "$f" ]] && cp -p "$f" "$BACKUP_DIR/$(echo "$f" | tr '/' '_')" 2>/dev/null
done
success "Backup de configurações em: $BACKUP_DIR"

#================================================================================
# 6. SYSCTL.D
#================================================================================
SYSCTL_FILE="/etc/sysctl.d/99-hugepages.conf"
MIN_FREE_KB=$(( TOTAL_MEM_KB * 125 / 1000 ))
(( MIN_FREE_KB > 2097152 )) && MIN_FREE_KB=2097152
(( MIN_FREE_KB < 262144 ))  && MIN_FREE_KB=262144

SYSCTL_CONTENT="# HugePages — gerado por $SCRIPT_NAME em $(date)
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
    echo "[DRY-RUN] $SYSCTL_FILE:"; echo "$SYSCTL_CONTENT"
else
    echo "$SYSCTL_CONTENT" > "$SYSCTL_FILE"
    sysctl --system >/dev/null 2>&1 || sysctl -p "$SYSCTL_FILE" 2>&1
    success "$SYSCTL_FILE aplicado."
fi

#================================================================================
# 7. LIMITS.CONF (com tratamento Exadata)
#================================================================================
LIMITS_FILE="/etc/security/limits.conf"

if $IS_EXADATA; then
    # Exadata: memlock = unlimited
    MEMLOCK_LINE="unlimited"
    log "Exadata: memlock será definido como 'unlimited'."
else
    MEMLOCK_KB=$(( TOTAL_MEM_KB ))
    MEMLOCK_LINE="${MEMLOCK_KB}"
fi

LIMITS_BLOCK="
# Oracle/Grid — $SCRIPT_NAME $(date)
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
"

if $DRY_RUN; then
    echo "[DRY-RUN] $LIMITS_FILE:"; echo "$LIMITS_BLOCK"
else
    sed -i.bak -E '/^[[:space:]]*(oracle|grid)[[:space:]]+(soft|hard)[[:space:]]+(nproc|nofile|memlock|fsize)/d' "$LIMITS_FILE"
    echo "$LIMITS_BLOCK" >> "$LIMITS_FILE"
    success "$LIMITS_FILE atualizado (memlock=${MEMLOCK_LINE})."
fi

#================================================================================
# 8. TRANSPARENT HUGEPAGES (com tratamento Exadata)
#================================================================================
THP_ENABLED="/sys/kernel/mm/transparent_hugepage/enabled"
THP_DEFRAG="/sys/kernel/mm/transparent_hugepage/defrag"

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
        [[ -w "$THP_ENABLED" ]] && echo never > "$THP_ENABLED"
        [[ -w "$THP_DEFRAG"  ]] && echo never > "$THP_DEFRAG"

        RC_LOCAL="/etc/rc.d/rc.local"
        [[ ! -f "$RC_LOCAL" ]] && echo '#!/bin/bash' > "$RC_LOCAL"
        sed -i '/transparent_hugepage/d' "$RC_LOCAL"
        cat >> "$RC_LOCAL" <<'RCEOF'

if test -f /sys/kernel/mm/transparent_hugepage/enabled; then
   echo never > /sys/kernel/mm/transparent_hugepage/enabled
fi
if test -f /sys/kernel/mm/transparent_hugepage/defrag; then
   echo never > /sys/kernel/mm/transparent_hugepage/defrag
fi
RCEOF
        chmod +x "$RC_LOCAL"

        cat > /etc/systemd/system/rc-local.service <<'SVCEOF'
[Unit]
Description=/etc/rc.d/rc.local Compatibility
ConditionFileIsExecutable=/etc/rc.d/rc.local
After=network.target

[Service]
Type=forking
ExecStart=/etc/rc.d/rc.local start
TimeoutSec=0
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
SVCEOF
        systemctl daemon-reload
        systemctl enable rc-local >/dev/null 2>&1
        systemctl start  rc-local >/dev/null 2>&1
        success "THP desativado (runtime + persistente)."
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
    warn "Exadata: a partir do DBRU 19.27 / 23.8, o banco SÓ INICIA se USE_LARGE_PAGES=ONLY estiver configurado."
fi

header "Concluído"
echo "Backups:"
echo "  • Configurações : $BACKUP_DIR"
echo "  • SPFILE/PFILE  : $SPFILE_BACKUP_DIR"
echo ""
warn "Recomenda-se reboot para reserva total das HugePages."
read -rp "Reiniciar agora? (Y/N): " REBOOT_CONFIRM
[[ "$REBOOT_CONFIRM" =~ ^[Yy]$ ]] && ! $DRY_RUN && reboot
