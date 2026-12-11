<div align="center">

# HUGEPAGES SETUP

<!--
██╗  ██╗██╗   ██╗ ██████╗ ███████╗██████╗  █████╗  ██████╗ ███████╗███████╗
██║  ██║██║   ██║██╔════╝ ██╔════╝██╔══██╗██╔══██╗██╔════╝ ██╔════╝██╔════╝
███████║██║   ██║██║  ███╗█████╗  ██████╔╝███████║██║  ███╗█████╗  ███████╗
██╔══██║██║   ██║██║   ██║██╔══╝  ██╔═══╝ ██╔══██║██║   ██║██╔══╝  ╚════██║
██║  ██║╚██████╔╝╚██████╔╝███████╗██║     ██║  ██║╚██████╔╝███████╗███████║
╚═╝  ╚═╝ ╚═════╝  ╚═════╝ ╚══════╝╚═╝     ╚═╝  ╚═╝ ╚═════╝ ╚══════╝╚══════╝
  Linux + Oracle Database · Exadata Ready · v1.1
-->

**Automação de HugePages para Oracle Database em Linux e Oracle Exadata**

[![Version](https://img.shields.io/badge/version-1.1.0-blueviolet)](#changelog)
[![License](https://img.shields.io/badge/license-MIT-green)](LICENSE)
[![Platform](https://img.shields.io/badge/Linux-OL%20%7C%20RHEL%20%7C%20Rocky%20%7C%20Alma-blue)](#compatibilidade)
[![Oracle](https://img.shields.io/badge/Oracle%20Database-11g%20%E2%86%92%2023ai-orange)](#compatibilidade)
[![Exadata](https://img.shields.io/badge/Exadata-X6%20%E2%86%92%20X11-red)](#comportamento-em-exadata)

</div>

> Script Bash para **calcular, configurar e validar HugePages (HugeTLB)** em servidores Linux destinados a Oracle Database. Inclui backup dos arquivos de configuração, tentativa de backup do SPFILE, ajustes persistentes de kernel, configuração de `memlock`, tratamento de Transparent Huge Pages (THP) e detecção de ambientes Oracle Exadata.
>
> **Atenção:** execute primeiro em ambiente de homologação. A configuração de memória do kernel afeta o sistema operacional inteiro e deve ser dimensionada de acordo com a carga e a arquitetura do servidor.

---

## Índice

- [Visão geral](#visão-geral)
- [Recursos](#recursos)
- [Compatibilidade](#compatibilidade)
- [Pré-requisitos](#pré-requisitos)
- [Instalação](#instalação)
- [Início rápido](#início-rápido)
- [Métodos de cálculo](#métodos-de-cálculo)
- [Configurações realizadas](#configurações-realizadas)
- [Comportamento em Exadata](#comportamento-em-exadata)
- [Backups](#backups)
- [Validação](#validação)
- [Configuração do Oracle Database](#configuração-do-oracle-database)
- [Segurança e impacto](#segurança-e-impacto)
- [Roadmap](#roadmap)
- [Changelog](#changelog)
- [Contribuindo](#contribuindo)
- [Licença](#licença)
- [Referências](#referências)

---

## Visão geral

A configuração de HugePages para Oracle Database envolve mais do que definir `vm.nr_hugepages`. É necessário dimensionar a memória compartilhada, considerar o tamanho de página do kernel, ajustar os limites de memória dos usuários do Oracle e avaliar a configuração de THP e os requisitos específicos da plataforma.

O **HUGEPAGES SETUP** reúne essas etapas em um único script interativo. O objetivo é reduzir tarefas manuais, padronizar a configuração e manter cópias dos arquivos que serão alterados.

### O que o script automatiza

| Área | Recurso |
|---|---|
| Dimensionamento | Três métodos de cálculo de HugePages |
| Kernel | Geração de `/etc/sysctl.d/99-hugepages.conf` |
| Permissões | Configuração de `vm.hugetlb_shm_group` quando `oinstall` é encontrado |
| Limites | Ajustes de `memlock`, `nproc`, `nofile` e `fsize` para `oracle` e `grid` |
| THP | Desativação no Linux padrão; tratamento específico para Exadata |
| Oracle | Tentativa de gerar PFILE e executar backup do SPFILE via RMAN |
| Plataforma | Detecção de Oracle Exadata e identificação de possíveis sinais de AMM |
| Segurança operacional | Backup com timestamp e modo de simulação `--dry-run` |
| Verificação | Exibição dos contadores de HugePages e orientações de validação no alert log |

---

## Recursos

- **Três métodos de cálculo:** por segmentos de memória compartilhada, percentual da RAM ou tamanho de SGA informado manualmente.
- **Margem de cálculo:** aplicação de 0,5% sobre a quantidade calculada de páginas.
- **Configuração persistente:** arquivo dedicado em `/etc/sysctl.d/`.
- **Limites de memória:** cálculo de `memlock` em KB no Linux padrão e configuração `unlimited` no perfil Exadata descrito pelo projeto.
- **THP:** configuração em runtime e persistente no Linux padrão; preservação da configuração existente em Exadata.
- **Backup:** cópia dos arquivos de configuração e tentativa de backup do SPFILE em formato PFILE e RMAN.
- **Idempotência pretendida:** o script foi projetado para evitar a acumulação de configurações duplicadas em execuções sucessivas.
- **Modo de simulação:** `--dry-run` apresenta as ações planejadas antes da aplicação.

> A lista acima descreve o comportamento pretendido pela versão 1.1.0. Consulte também a seção [Pontos a validar antes de produção](#pontos-a-validar-antes-de-produção), pois alguns itens da documentação original precisam ser alinhados à implementação do script.

---

## Compatibilidade

A matriz abaixo representa a compatibilidade declarada para o projeto. A validação deve ser repetida na distribuição, versão de kernel, arquitetura e release de Oracle Database utilizados no ambiente de destino.

### Sistemas operacionais

| Sistema operacional | Versões declaradas |
|---|---|
| Oracle Linux | 7, 8 e 9 (UEK e RHCK) |
| Red Hat Enterprise Linux | 7, 8 e 9 |
| Rocky Linux | 8 e 9 |
| AlmaLinux | 8 e 9 |

### Kernels

| Kernel | Origem declarada |
|---|---|
| `3.10.x` | OL7 / RHEL 7 |
| `4.14.x` | OL8 / RHEL 8 |
| `4.18.x` | OL8 / RHEL 8 |
| `5.4.x` | OL8 UEK |
| `5.14.x` | OL9 / RHEL 9 |
| `5.15.x` | OL9 UEK7 |

### Arquiteturas e plataformas

- x86_64 (Intel e AMD)
- ARM64 em Oracle Linux 8 ou superior
- Oracle Exadata, da geração X6 até as gerações indicadas no projeto (incluindo X10M e X11)

### Oracle Database

| Produto | Versões declaradas |
|---|---|
| Oracle Database | 11.2.0.4, 12.1, 12.2, 18c, 19c, 21c e 23ai |
| Grid Infrastructure / ASM | 11.2 ou superior |

---

## Pré-requisitos

- Execução como `root` (UID 0).
- Bash 4.2 ou superior.
- Distribuição Linux compatível e suporte a HugeTLB no kernel.
- Utilitários do sistema: `awk`, `sed`, `grep`, `cut`, `ipcs`, `free`, `sysctl`, `systemctl`, `ps`, `df`, `getent` e `su`.
- Para operações Oracle: Oracle Database instalado e ferramentas SQL*Plus e RMAN disponíveis no ambiente do usuário `oracle`.
- Grupo `oinstall` existente, caso seja necessário configurar `vm.hugetlb_shm_group`.
- Preferencialmente, bancos Oracle em execução para permitir o dimensionamento baseado nos segmentos de memória compartilhada.
- AMM (`MEMORY_TARGET` / `MEMORY_MAX_TARGET`) não deve estar habilitado para a SGA que utilizará HugePages. Avalie a migração para ASMM antes da aplicação.
- Janela de manutenção e plano de rollback, incluindo reboot quando necessário.

**Observação sobre AMM:** a verificação descrita na versão 1.1.0 utiliza o uso de `/dev/shm` como indício. Esse indicador não substitui a consulta aos parâmetros de memória de cada instância Oracle.

---

## Instalação

Copie o script para um diretório administrativo e restrinja as permissões:

```bash
install -o root -g root -m 0750 hugepages_setup.sh /usr/local/sbin/hugepages_setup.sh
```

Não há instalação de pacotes Python, bibliotecas externas ou agentes adicionais. Alguns recursos opcionais dependem das ferramentas Oracle (`sqlplus` e `rman`) e de utilitários presentes no sistema operacional.

---

## Início rápido

**1. Revise as opções e execute a simulação:**

```bash
/usr/local/sbin/hugepages_setup.sh --help
/usr/local/sbin/hugepages_setup.sh --dry-run
```

**2. Depois de revisar o cálculo e as alterações propostas, execute em modo interativo:**

```bash
/usr/local/sbin/hugepages_setup.sh
```

**3. Após a janela de manutenção e o reboot, quando aplicável, confira o estado do sistema:**

```bash
grep -E 'Huge|Hugetlb' /proc/meminfo

cat /sys/kernel/mm/transparent_hugepage/enabled
cat /sys/kernel/mm/transparent_hugepage/defrag

sysctl vm.nr_hugepages
sysctl vm.hugetlb_shm_group
```

### Opções de execução

| Comando | Descrição |
|---|---|
| `./hugepages_setup.sh` | Execução interativa |
| `./hugepages_setup.sh --dry-run` | Mostra as ações planejadas sem aplicar a configuração pretendida |
| `./hugepages_setup.sh --help` | Exibe a ajuda |

---

## Métodos de cálculo

O script oferece três métodos. A escolha deve considerar se as instâncias estão em execução, se o servidor hospeda múltiplos bancos e se o dimensionamento já foi definido pelo DBA ou pela arquitetura do ambiente.

### Método 1 — Segmentos de memória compartilhada

Utiliza a saída de `ipcs -m` para somar os segmentos de memória compartilhada identificados no host. A partir do tamanho de página HugeTLB informado em `/proc/meminfo`, calcula a quantidade necessária e adiciona uma página por segmento, conforme a lógica descrita para o método baseado no MOS 401749.1. Em seguida, aplica a margem de 0,5%.

```bash
# Exemplo ilustrativo
TOTAL_SEG_BYTES=9663676416
HPG_SZ_KB=2048
NUM_SEG=4608

PAGES_RAW=$(( (TOTAL_SEG_BYTES / (HPG_SZ_KB * 1024)) + NUM_SEG ))
```

**Vantagem:** utiliza os segmentos existentes no servidor como base para o dimensionamento.

**Limitação:** depende de segmentos de memória compartilhada presentes no momento da execução. Em hosts consolidados, confirme que os segmentos considerados correspondem às instâncias e aplicações que devem utilizar HugePages.

### Método 2 — Percentual da RAM

Calcula uma quantidade estimada de HugePages com base em um percentual da memória física total. O percentual padrão apresentado pelo script é 60%, podendo ser informado durante a execução.

```bash
# Exemplo ilustrativo: 60% de aproximadamente 16 GB
TOTAL_MEM_MB=15992
PERCENT=60
HPG_SZ_KB=2048

SGA_MB=$(( TOTAL_MEM_MB * PERCENT / 100 ))
PAGES_RAW=$(( SGA_MB * 1024 / HPG_SZ_KB ))
```

**Vantagem:** pode ser utilizado mesmo quando o banco está parado.

**Limitação:** é uma estimativa e não representa necessariamente a SGA efetiva nem a memória que deve ser reservada para todas as instâncias.

### Método 3 — SGA informada manualmente

Recebe o tamanho consolidado de SGA em GB e calcula a quantidade correspondente de HugePages.

```bash
# Exemplo ilustrativo: SGA consolidada de 9 GB
SGA_GB=9
HPG_SZ_KB=2048

PAGES_RAW=$(( SGA_GB * 1024 * 1024 / HPG_SZ_KB ))
```

**Vantagem:** permite um cálculo determinístico quando o dimensionamento de memória já é conhecido.

**Limitação:** depende de uma informação correta e atualizada sobre a SGA total das instâncias que utilizarão HugePages.

### Margem de segurança

A versão 1.1.0 aplica uma margem adicional de **0,5%** ao resultado bruto, com arredondamento para cima por meio de `awk`.

A margem não substitui o dimensionamento correto. Valide a quantidade calculada, a memória necessária ao sistema operacional e os demais consumidores de RAM antes de aplicar a configuração.

---

## Configurações realizadas

### Parâmetros de kernel

O script gera o arquivo:

```text
/etc/sysctl.d/99-hugepages.conf
```

Exemplo de conteúdo:

```ini
vm.nr_hugepages = 4631
vm.hugetlb_shm_group = 54321
vm.swappiness = 2
vm.vfs_cache_pressure = 150
vm.min_free_kbytes = 2048000
```

Os valores são ilustrativos. `vm.nr_hugepages` e `vm.hugetlb_shm_group` dependem do ambiente. Os demais parâmetros também afetam o comportamento global de memória do Linux e devem ser avaliados para a carga do servidor.

### Limites de usuário

O arquivo configurado é:

```text
/etc/security/limits.conf
```

O script define limites para os usuários `oracle` e `grid`:

| Parâmetro | Linux padrão | Perfil Exadata descrito pelo projeto |
|---|---:|---:|
| `nproc` | `16384` | `16384` |
| `nofile` | `65536` | `65536` |
| `fsize` | `unlimited` | `unlimited` |
| `memlock` | RAM total em KB | `unlimited` |

**Unidade de `memlock`:** o valor numérico configurado em `limits.conf` é expresso em KB. O script utiliza a memória total convertida para KB no Linux padrão.

As alterações em `limits.conf` normalmente são aplicadas a novas sessões. Encerre e abra novamente as sessões dos usuários Oracle/Grid antes de validar os limites efetivos.

### Transparent Huge Pages (THP)

O comportamento descrito para a versão 1.1.0 é:

| Ambiente | Comportamento |
|---|---|
| Linux padrão | Define THP como `never` em runtime e configura persistência por `rc.local` e `rc-local.service` |
| Exadata | Preserva a configuração existente e apresenta orientação sobre `madvise` no Exadata System Software 25.1+ |

Valide a política de THP recomendada para a versão exata do Oracle Linux, UEK e Exadata System Software utilizada. Não altere esse comportamento em Exadata sem consultar a documentação aplicável à plataforma.

---

## Comportamento em Exadata

O script tenta identificar Oracle Exadata por meio de informações do sistema, arquivos e diretórios específicos da plataforma, incluindo `/etc/oracle-release`, `/opt/oracle.SupportTools` e dados DMI.

Quando a plataforma é identificada, a versão 1.1.0 descreve os seguintes ajustes e orientações:

| Item | Comportamento descrito |
|---|---|
| `memlock` | Configurado como `unlimited` |
| Dimensionamento | Considera a soma da memória compartilhada identificada no host; confirme a correspondência com as SGAs das instâncias |
| THP | Preserva o estado existente e alerta sobre `madvise` no System Software 25.1+ |
| `USE_LARGE_PAGES` | Exibe alerta relacionado aos requisitos de DBRU informados no projeto |

Trecho ilustrativo da saída:

```text
[OK]      Plataforma EXADATA detectada.
[INFO]    Aplicando recomendações específicas para Exadata.
[AVISO]   Verifique a política de THP recomendada para sua versão do Exadata.
```

**Importante:** Exadata possui recomendações específicas por release. Não generalize uma configuração de THP ou de `USE_LARGE_PAGES` para todas as gerações e versões de software. Confirme os requisitos no MOS e na documentação Oracle correspondentes ao ambiente.

---

## Backups

A versão 1.1.0 prevê diretórios de backup com timestamp em `/root`.

### Arquivos de configuração

```text
/root/hugepages_backup_YYYYMMDD_HHMMSS/
├── _etc_sysctl.conf
├── _etc_sysctl.d_99-hugepages.conf
├── _etc_security_limits.conf
├── _etc_rc.d_rc.local
├── _etc_systemd_system_rc-local.service
└── _etc_default_grub
```

Os arquivos são copiados quando existem. A lista representa os caminhos previstos pelo projeto; a presença de cada arquivo depende do sistema e da implementação executada.

### SPFILE e PFILE

```text
/root/spfile_backup_YYYYMMDD_HHMMSS/
├── pfile_ORCL_YYYYMMDD_HHMMSS.ora
└── spfile_ORCL_*.bak
```

A estratégia descrita é:

1. Tentar gerar um PFILE a partir do SPFILE por meio do SQL*Plus, conectado como `SYSDBA`.
2. Tentar executar `BACKUP SPFILE` via RMAN, quando disponível.
3. Caso não seja possível acessar uma instância, informar que o backup não foi realizado e orientar a criação manual.

O PFILE em texto pode ser utilizado como referência para recuperação e análise dos parâmetros. Armazene esses arquivos com controle de acesso adequado, pois podem conter informações sensíveis sobre a configuração do banco.

---

## Validação

### Estado de HugePages no Linux

```bash
grep -E 'Huge|Hugetlb' /proc/meminfo
```

Exemplo ilustrativo:

```text
HugePages_Total:    4631
HugePages_Free:       32
HugePages_Rsvd:       11
Hugepagesize:       2048 kB
Hugetlb:         9484288 kB
```

- `HugePages_Total`: total de páginas configuradas/alocadas pelo kernel.
- `HugePages_Free`: páginas ainda livres.
- `HugePages_Rsvd`: páginas reservadas para alocações.
- `Hugepagesize`: tamanho de cada página HugeTLB.
- `Hugetlb`: memória total do pool HugeTLB.

Uma quantidade baixa em `HugePages_Free` pode indicar que as páginas estão sendo utilizadas, mas deve ser analisada em conjunto com as instâncias, o tamanho da SGA e os demais contadores.

### Estado de THP

```bash
cat /sys/kernel/mm/transparent_hugepage/enabled
cat /sys/kernel/mm/transparent_hugepage/defrag
```

A saída mostra a política ativa entre colchetes. O resultado esperado depende da política aplicável ao sistema operacional e à plataforma.

### Alert log do Oracle Database

Localize a seção de páginas de memória suportadas no alert log:

```bash
grep -A 10 'Supported system pagesize' \
  "$ORACLE_BASE"/diag/rdbms/*/*/trace/alert_*.log | tail -20
```

Exemplo ilustrativo:

```text
PAGESIZE  AVAILABLE_PAGES  EXPECTED_PAGES  ALLOCATED_PAGES  ERROR(s)
  2048K             4631            4610             4610        NONE
```

Compare `EXPECTED_PAGES` e `ALLOCATED_PAGES` e confirme que `ERROR(s)` não apresenta erros. Os valores variam conforme a SGA, o tamanho da página e a configuração do host.

---

## Configuração do Oracle Database

A configuração do kernel, por si só, não garante que a SGA será alocada em HugePages. A instância também precisa estar configurada de acordo com a arquitetura de memória adotada.

Exemplo de parâmetros para uma configuração ASMM — **ajuste os valores ao dimensionamento real do banco**:

```sql
ALTER SYSTEM SET use_large_pages      = ONLY SCOPE=SPFILE SID='*';
ALTER SYSTEM SET sga_max_size         = 9G   SCOPE=SPFILE SID='*';
ALTER SYSTEM SET sga_target           = 9G   SCOPE=SPFILE SID='*';
ALTER SYSTEM SET pga_aggregate_target = 2G   SCOPE=SPFILE SID='*';
ALTER SYSTEM SET pga_aggregate_limit  = 4G   SCOPE=SPFILE SID='*';
```

Após revisar os parâmetros e planejar a janela de manutenção, reinicie a instância:

```sql
SHUTDOWN IMMEDIATE;
STARTUP;
```

`USE_LARGE_PAGES=ONLY` exige que a alocação de Large Pages seja atendida para a inicialização da instância. Se não houver páginas suficientes ou se a configuração estiver incorreta, a instância poderá não iniciar. Utilize esse modo somente após validar o dimensionamento e preparar um plano de recuperação.

### AMM e HugePages

A utilização de AMM por meio de `MEMORY_TARGET` / `MEMORY_MAX_TARGET` é incompatível com o uso de HugePages para a SGA. Para utilizar HugePages, avalie a adoção de ASMM, com `SGA_TARGET` e `PGA_AGGREGATE_TARGET`, conforme a versão e as recomendações Oracle aplicáveis.

---

## Segurança e impacto

Antes de executar em produção, considere os seguintes pontos:

- Execute como `root` e utilize uma janela de manutenção aprovada.
- Faça backup dos arquivos antes de alterá-los e confirme que o plano de rollback está funcional.
- Revise o cálculo de HugePages e a memória que permanecerá disponível para o Linux e demais processos.
- Avalie os parâmetros globais de memória (`swappiness`, `vfs_cache_pressure` e `min_free_kbytes`) para a carga do host.
- Confirme a configuração de `memlock` para os usuários e sessões que iniciam as instâncias.
- Verifique a política de THP específica da distribuição, kernel e plataforma Exadata.
- Faça backup do SPFILE/PFILE e proteja os arquivos gerados com permissões restritas.
- Não armazene senhas ou credenciais em logs, scripts ou no repositório.
- Valide a configuração em homologação antes de aplicá-la em produção.
- Planeje o reboot quando necessário para garantir a reserva de HugePages.

### Pontos a validar antes de produção

A revisão do README identificou itens que devem ser conferidos diretamente no `hugepages_setup.sh` antes de afirmar que a versão 1.1.0 possui todas as garantias descritas:

1. **`--dry-run`:** a implementação fornecida cria o diretório de backup do SPFILE antes de verificar o modo de simulação. Portanto, a descrição “nenhuma alteração no sistema de arquivos” não é totalmente precisa até que esse comportamento seja ajustado.
2. **Idempotência de `limits.conf`:** confira a expressão utilizada para remover entradas anteriores de `oracle` e `grid`. Na versão apresentada, o padrão parece procurar um caractere `*` antes desses nomes, o que pode não remover as entradas geradas pelo próprio script.
3. **`shmmax` e `shmall`:** esses parâmetros aparecem no changelog e na descrição de funcionalidades, mas não foi possível identificar a validação correspondente no trecho de implementação fornecido.
4. **THP em Exadata:** o texto descreve tratamento específico para Exadata System Software 25.1+, enquanto o trecho apresentado preserva a configuração atual sempre que detecta Exadata. Confirme se a detecção de versão é necessária e se está implementada.
5. **Cálculo pelo `ipcs -m`:** confirme que todos os segmentos somados pertencem às instâncias que devem utilizar HugePages e que o cálculo atende ao cenário de consolidação do host.

Esses pontos não invalidam a proposta do projeto, mas precisam ser reconciliados entre código, documentação e testes antes de divulgar o script como pronto para qualquer ambiente de produção.

---

## Roadmap

| Versão | Escopo |
|---|---|
| **v1.0** | Três métodos de cálculo, `sysctl.d`, `limits.conf`, THP e backup |
| **v1.1** | Backup de SPFILE, detecção de Exadata, `memlock`, `--dry-run` e validações adicionais |
| **v1.2** | Suporte a `kernel.shmall` automático e aplicação sem reboot, quando tecnicamente possível |
| **v1.3** | Opções `--apply-only` e `--calculate-only` para integração com automação e CI/CD |
| **v2.0** | Integração com ORAchk e relatório JSON de conformidade |
| **RFC** | Proposta para integração de configurações HugePages ao pacote `oracle-database-preinstall` |

---

## Changelog

### v1.1.0 — 2025-03-17

- Adicionado backup automatizado do SPFILE por PFILE e RMAN.
- Adicionada detecção e tratamento específico para Oracle Exadata.
- Incluída configuração de `memlock` como `unlimited` no perfil Exadata descrito pelo projeto.
- Incluídas orientações de dimensionamento para ambientes consolidados.
- Adicionado tratamento de THP para Exadata.
- Incluídas verificações adicionais relacionadas a memória compartilhada e AMM.
- Adicionado modo `--dry-run`.
- Ampliado o conjunto de arquivos considerados no backup.
- Adicionado cálculo proporcional de `vm.min_free_kbytes`.

### v1.0.0 — 2025-03-16

- Versão inicial, consolidando procedimentos baseados na documentação Oracle, Red Hat e scripts auxiliares de cálculo.

---

## Contribuindo

Contribuições, testes e relatos de compatibilidade são bem-vindos. Áreas de interesse:

- Testes em Oracle Linux 8/9 com UEK7 e validação de THP.
- Testes em Exadata X10M e X11.
- Validação com Oracle Database 23ai e diferentes configurações de `USE_LARGE_PAGES`.
- Integração com Ansible por meio de uma role dedicada.
- Testes automatizados com Bats-core.
- Validação em Oracle Cloud Infrastructure (OCI), incluindo shapes com suporte a HugePages.

Ao abrir uma issue ou pull request, informe a distribuição, versão do kernel, arquitetura, versão do Oracle Database e os resultados dos testes realizados. Não inclua informações sensíveis, credenciais ou dados de produção.

---

## Licença

Distribuído sob a licença [MIT](LICENSE). Copyright © Acacio LR.

---

## Referências

- [My Oracle Support — Doc ID 401749.1](https://support.oracle.com) — HugePages on Oracle Linux.
- [My Oracle Support — Doc ID 749851.1](https://support.oracle.com) — AMM e incompatibilidade com HugePages.
- [My Oracle Support — Doc ID 361468.1](https://support.oracle.com) — HugePages: What It Is and What It Is Not.
- [Oracle Database 19c — Linux Installation Guide](https://docs.oracle.com/en/database/oracle/oracle-database/19/ladbi/index.html).
- [Oracle Exadata Database Machine — Documentation](https://docs.oracle.com/en/engineered-systems/exadata-database-machine/).
- [Red Hat Enterprise Linux 9 — Documentation](https://access.redhat.com/documentation/en-us/red_hat_enterprise_linux/9).
- [Linux Kernel — HugeTLB Pages](https://www.kernel.org/doc/html/latest/admin-guide/mm/hugetlbpage.html).

---

## Código-fonte

O código-fonte deve permanecer no arquivo [`hugepages_setup.sh`](./hugepages_setup.sh), na raiz do repositório. Mantenha o README focado em instalação, operação, comportamento e validação; isso facilita revisar o script sem duplicar centenas de linhas de código na documentação.
