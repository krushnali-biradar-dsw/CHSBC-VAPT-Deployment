#!/bin/bash
# Checks package versions inside the running pods, in every namespace.
# Read-only, apart from one short-lived pod used to look inside init-frontend.
# Usage: bash check-cve.sh [namespace for the temporary pod]
NS=${1:-unifyai}
REG=993314097879.dkr.ecr.ap-south-1.amazonaws.com/chsbc
echo "Cluster: $(kubectl config current-context)"
echo "Date:    $(date)"; echo

ALL=$(kubectl get pods -A --field-selector=status.phase=Running -o go-template='{{range .items}}{{$p:=.metadata.name}}{{$n:=.metadata.namespace}}{{range .spec.containers}}S {{$n}} {{$p}} {{.name}} {{.image}}{{"\n"}}{{end}}{{range .spec.initContainers}}N {{$n}} {{$p}} {{.name}} {{.image}}{{"\n"}}{{end}}{{range .status.containerStatuses}}I {{$n}} {{$p}} {{.name}} {{.imageID}}{{"\n"}}{{end}}{{end}}')
[ -z "$ALL" ] && { echo "Could not list pods"; exit 2; }

BAD=0; TMPD=$(mktemp -d); trap 'rm -rf "$TMPD"' EXIT
F='%-39s %-16s %-15s %-25s %-25s %s\n'
row() { printf "$F" "$@"; }
ge() { [ "$(printf '%s\n' "$2" "$1" | sort -V | head -1)" = "$2" ]; }
short() { echo "${1#$REG/}"; }

verdict() {  # image cve package installed required
  if [ -z "$4" ]; then r="COULD NOT CHECK"; BAD=1
  elif ge "$4" "$5"; then r=FIXED
  else r=VULNERABLE; BAD=1; fi
  row "$(short "$1")" "$2" "$3" "${4:--}" "$5" "$r"
}
# One "ns pod container image" line for each different image build whose name starts with $1
pods() {
  echo "$ALL" | awk -v p="$REG/$1" '$1=="I"{id[$2,$3,$4]=$5} $1=="S" && index($5,p)==1{s[++n]=$2" "$3" "$4" "$5; k[n]=$2 SUBSEP $3 SUBSEP $4}
    END{for(i=1;i<=n;i++){split(s[i],f," "); u=f[4] id[k[i]]; if(!seen[u]++) print s[i]}}'
}
kx() { local n=$1 p=$2 c=$3; shift 3; kubectl -n "$n" exec "$p" -c "$c" -- "$@" </dev/null 2>/dev/null; }

deb()  { kx "$1" "$2" "$3" dpkg-query -W -f='${source:Package} ${Version}\n' | awk -v s="$4" '$1==s{print $2}' | sort -V | head -1; }
rpmv() { kx "$1" "$2" "$3" rpm -q --qf '%{VERSION}-%{RELEASE}\n' "$4" | grep -v 'not installed' | sort -V | head -1; }
pyv()  { kx "$1" "$2" "$3" python -c "from importlib.metadata import version; print(version('$4'))" | tail -1; }
gomod() { kx "$1" "$2" "$3" cat "$5" | grep -a -m1 -oE "$4[[:space:]]+v[0-9]+\.[0-9]+\.[0-9]+" | head -1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+$'; }

check() {  # image-prefix package required "cve list" reader args...
  local pre=$1 pkg=$2 cves; IFS=' ' read -ra cves <<< "$3"; shift 3
  local found; found=$(pods "$pre")
  [ -z "$found" ] && { row "$pre" "-" "$pkg" "-" "-" "NOT RUNNING ON THIS CLUSTER"; return; }
  while read -r n p c img; do
    local v; v=$("$1" "$n" "$p" "$c" "${@:2}")
    for x in "${cves[@]}"; do verdict "$img" "${x%%=*}" "$pkg" "$v" "${x#*=}"; done
  done <<< "$found"
}

row IMAGE CVE PACKAGE INSTALLED REQUIRED RESULT
check ide-eks:        linux-libc-dev "CVE-2026-43042=6.8.0-151.151" deb linux
check mlflow:         kernel-headers "CVE-2026-99362=4.18.0-553.190.1.el8_10 CVE-2026-52910=4.18.0-553.197.1.el8_10" rpmv kernel-headers
check pgadmin4:       authlib        "CVE-2026-96760=1.9.0" pyv authlib
check postgres-chsbc: postgresql-17  "CVE-2026-6460=17.12-0+deb13u1" deb postgresql-17

# init-frontend is an init container that has already finished, so look inside its image with a temporary pod
IMGS=$(echo "$ALL" | awk -v p="$REG/init-frontend:" '($1=="N"||$1=="S") && index($5,p)==1{print $5}' | sort -u)
[ -z "$IMGS" ] && row init-frontend: - curl - - "NOT RUNNING ON THIS CLUSTER"
i=0
for img in $IMGS; do
  i=$((i+1)); T=cve-check-$$-$i
  kubectl -n "$NS" run $T --image="$img" --restart=Never --annotations=sidecar.istio.io/inject=false \
    --command -- rpm -q --qf 'VER %{NAME} %{VERSION}-%{RELEASE}\n' curl libcurl >/dev/null
  for _ in $(seq 30); do
    case $(kubectl -n "$NS" get pod $T -o jsonpath='{.status.phase}') in Succeeded|Failed) break;; esac; sleep 2
  done
  OUT=$(kubectl -n "$NS" logs $T 2>/dev/null)
  kubectl -n "$NS" delete pod $T --wait=false >/dev/null
  for p in curl libcurl; do
    verdict "$img" CVE-2026-11856 $p "$(echo "$OUT" | awk -v p=$p '$1=="VER" && $2==p {print $3}')" 7.61.1-34.el8_10.18
  done
done

check model-deployment:r-serve       linux-libc-dev "CVE-2026-99362=7.3.3-1" deb linux
check seldonio/seldon-core-operator: keda/v2        "CVE-2026-77524=2.21.0"  gomod github.com/kedacore/keda/v2 /manager
check seldonio/seldon-core-executor: keda/v2        "CVE-2026-77524=2.21.0"  gomod github.com/kedacore/keda/v2 /executor

# Kong: both CVEs need HTTP/2 on a listener, so also check whether it is on
port=18443; found=$(pods kong-v1.1:)
[ -z "$found" ] && row kong-v1.1: - nginx - - "NOT RUNNING ON THIS CLUSTER"
[ -n "$found" ] && while read -r n p c img; do
  ver=$(kubectl -n "$n" exec "$p" -c "$c" -- /usr/local/openresty/nginx/sbin/nginx -v </dev/null 2>&1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)
  kv=$(kx "$n" "$p" "$c" kong version | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)
  conf=$(kx "$n" "$p" "$c" sh -c 'cat /usr/local/kong/nginx*.conf')
  if ! echo "$conf" | grep -qE '^ *listen '; then cfg=unknown
  elif echo "$conf" | grep -E '^ *(listen |http2 )' | grep -vE 'http2 +off' | grep -q http2; then cfg=on
  else cfg=off; fi
  kubectl -n "$n" port-forward "pod/$p" $port:8443 >/dev/null 2>&1 </dev/null & pf=$!
  sleep 4
  out=$(echo | timeout 10 openssl s_client -connect localhost:$port -alpn h2,http/1.1 2>/dev/null)
  kill $pf 2>/dev/null; wait $pf 2>/dev/null; port=$((port+1))
  if echo "$out" | grep -q 'ALPN protocol: h2'; then live=on
  elif echo "$out" | grep -q 'BEGIN CERTIFICATE'; then live=off
  else live=unknown; fi
  if [ -n "$ver" ] && { ge "$ver" 1.31.9 || { ge "$ver" 1.30.7 && ! ge "$ver" 1.31.0; }; }; then r=FIXED
  elif [ -n "$kv" ] && ge "$kv" 3.9.5 && ! ge "$kv" 3.10.0; then r="FIXED (patched by Kong $kv)"
  elif [ $cfg = on ] || [ $live = on ]; then r="VULNERABLE (HTTP/2 is on)"; BAD=1
  elif [ $cfg = off ] && [ $live = off ]; then r="MITIGATED (HTTP/2 off, nginx not patched)"
  else r="COULD NOT CHECK"; BAD=1; fi
  for x in CVE-2026-123007 CVE-2026-123633; do row "$(short "$img")" $x nginx "${ver:--}" "1.30.7 or 1.31.9" "$r"; done
done <<< "$found"

echo; echo "== Running pods that still use an old image"
echo "$ALL" | awk '$1=="S"||$1=="N"{print $2"/"$3, $5, ($1=="N"?"(init)":"")}' \
 | grep -E '/(ide-eks:0\.5|mlflow:v9|init-frontend:v4|pgadmin4:v3\.1-fix1|postgres-chsbc:17\.11) ' || echo "none"
exit $BAD
