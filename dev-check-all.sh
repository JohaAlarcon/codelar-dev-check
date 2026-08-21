#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# dev-check-all.sh — Vista de manager: corre el dev-check para TODOS los devs
# del roster (TEAM) y arma una tabla consolidada del equipo en un solo archivo.
#
# Por defecto corre SIN AI (rápido y determinístico). Pasa --analyze para sumar
# el coaching AI a cada reporte individual (mucho más lento).
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEV_SCRIPT="${SCRIPT_DIR}/dev_check.py"
TODAY="$(date -u +%Y-%m-%d)"
OUT_DIR="${SCRIPT_DIR}/reportes/${TODAY}"
TEAM_REPORT="${SCRIPT_DIR}/Reporte_Equipo_${TODAY}.md"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'
info()  { echo -e "${GREEN}$*${NC}"; }
warn()  { echo -e "${YELLOW}$*${NC}"; }
error() { echo -e "${RED}$*${NC}"; }
die()   { error "$*"; exit 1; }

EXTRA_ARGS=()
[[ "${1:-}" == "--analyze" ]] && EXTRA_ARGS+=(--analyze)

# Roster: mismos nombres que TEAM en dev_check.py
DEVS=("Omar G." "Mario A." "Diego D." "Christian C." "Damian L." "Juan M." "José F.")

find_python() {
    local -a candidates=(python3.13 python3.12 python3.11 python3.10 python3 python)
    for c in "${candidates[@]}"; do
        if command -v "${c}" &>/dev/null; then
            local ver; ver="$("${c}" -c 'import sys; print(sys.version_info >= (3,10))' 2>/dev/null)"
            if [[ "${ver}" == "True" ]]; then command -v "${c}"; return 0; fi
        fi
    done
    return 1
}

PYTHON_CMD="$(find_python)" || die "Python 3.10+ no encontrado."
[[ -f "${DEV_SCRIPT}" ]] || die "No se encontró ${DEV_SCRIPT}"
if [[ -f "${SCRIPT_DIR}/.env" ]]; then set -a; source "${SCRIPT_DIR}/.env" 2>/dev/null || true; set +a; fi
[[ -n "${CLICKUP_API_KEY:-}" ]] || die "CLICKUP_API_KEY no configurada."

mkdir -p "${OUT_DIR}"

echo -e "${CYAN}─────────────────────────────────────────────${NC}"
echo -e "${CYAN}  Vista de Equipo — Dev-Check — ${TODAY}${NC}"
echo -e "${CYAN}─────────────────────────────────────────────${NC}"

# Encabezado del reporte consolidado
{
  echo "# Vista de Equipo — Dev-Check — ${TODAY}"
  echo ""
  echo "Resumen por desarrollador. Detalle individual en \`reportes/${TODAY}/\`."
  echo ""
  echo "| Dev | Activas | Terminadas | En QA | En progreso | Pendientes | Bloqueadas | Metas ✅ | Est/Gast |"
  echo "|-----|:------:|:----------:|:-----:|:-----------:|:----------:|:----------:|:--------:|:--------:|"
} > "${TEAM_REPORT}"

# Corre cada dev, guarda su reporte y extrae las métricas clave para la tabla.
for dev in "${DEVS[@]}"; do
    echo -e "${CYAN}▶ ${dev}${NC}"
    if ! ${PYTHON_CMD} "${DEV_SCRIPT}" --dev "${dev}" ${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"} 2>&1 \
            | grep -v '\[ERROR\] GET.*time_in_status' | grep -v '^Reporte generado'; then
        warn "  ⚠ Falló ${dev}, lo salto."
        printf '| %s | ⚠ error | | | | | | | |\n' "${dev}" >> "${TEAM_REPORT}"
        continue
    fi

    src="${SCRIPT_DIR}/Mi_Reporte_${TODAY}.md"
    if [[ ! -f "${src}" ]]; then
        warn "  ⚠ Sin reporte para ${dev}."
        printf '| %s | ⚠ sin datos | | | | | | | |\n' "${dev}" >> "${TEAM_REPORT}"
        continue
    fi

    # Guarda copia individual (slug del nombre)
    slug="$(echo "${dev}" | tr ' .' '__' )"
    cp "${src}" "${OUT_DIR}/${slug}_${TODAY}.md"

    # Extrae métricas del "pulso" y cuenta metas cumplidas (✅) del reporte.
    read -r activas terminadas qa progreso pendientes bloqueadas estgast metas_ok metas_tot < <(
        "${PYTHON_CMD}" - "${src}" <<'PY'
import re, sys
t = open(sys.argv[1], encoding="utf-8").read()
def g(label):
    m = re.search(rf"{label}\s*:\s*([0-9.]+)", t)
    return m.group(1) if m else "0"
activas    = g("Total activas")
terminadas = g("Terminadas")
qa         = g("En QA")
progreso   = g("En progreso")
pendientes = g("Pendientes")
bloqueadas = g("Bloqueadas")
m = re.search(r"Estimado/Gastado\s*:\s*([0-9.]+h\s*/\s*[0-9.]+h)", t)
estgast = m.group(1).replace(" ", "") if m else "-"
# Metas: bloque "Cumplimiento del lineamiento"
block = re.search(r"Cumplimiento del lineamiento.*?```(.*?)```", t, re.S)
ok = tot = 0
if block:
    for line in block.group(1).splitlines():
        if "✅" in line or "❌" in line or "⚠" in line:
            tot += 1
            if "✅" in line:
                ok += 1
print(activas, terminadas, qa, progreso, pendientes, bloqueadas, estgast, ok, tot)
PY
    )

    printf '| %s | %s | %s | %s | %s | %s | %s | %s/%s | %s |\n' \
        "${dev}" "${activas}" "${terminadas}" "${qa}" "${progreso}" \
        "${pendientes}" "${bloqueadas}" "${metas_ok}" "${metas_tot}" "${estgast}" \
        >> "${TEAM_REPORT}"

    # Marca visible en consola si el dev NO tiene tareas asignadas
    if [[ "${activas}" == "0" ]]; then
        warn "  ⚠ ${dev} NO tiene tareas activas asignadas en el sprint."
    else
        info "  ✓ ${dev}: ${activas} activas (${metas_ok}/${metas_tot} metas)."
    fi
done

{
  echo ""
  echo "_Generado el ${TODAY} por dev-check-all. Metas ✅ = dimensiones del lineamiento en verde._"
} >> "${TEAM_REPORT}"

echo ""
info "Listo. Vista de equipo: ${TEAM_REPORT}"
info "Reportes individuales: ${OUT_DIR}/"
echo ""
cat "${TEAM_REPORT}"
