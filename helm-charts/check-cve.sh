#!/bin/bash
# Checks the package versions inside the running pods. Read-only, apart from one temporary pod.
NS=${1:-unifyai}
REG=993314097879.dkr.ecr.ap-south-1.amazonaws.com/chsbc

LIST=$(kubectl -n $NS get pods -o go-template='{{range .items}}{{$p:=.metadata.name}}{{range .spec.containers}}{{$p}} {{.name}} {{.image}}{{"\n"}}{{end}}{{range .spec.initContainers}}{{$p}} init:{{.name}} {{.image}}{{"\n"}}{{end}}{{end}}')

verdict() {  # name cve package installed required
  if [ -z "$4" ]; then r="COULD NOT CHECK"
  elif [ "$(printf '%s\n' "$5" "$4" | sort -V | head -1)" = "$5" ]; then r="FIXED"
  else r="VULNERABLE"; fi
  printf '%-22s %-15s %-15s %-26s %-26s %s\n' "$1" "$2" "$3" "${4:--}" "$5" "$r"
}

check() {  # image cve package required command...
  img=$1; cve=$2; pkg=$3; req=$4; shift 4
  found=$(echo "$LIST" | awk -v i="$REG/$img" '$3==i && $2 !~ /^init:/ {print $1, $2}')
  [ -z "$found" ] && { printf '%-22s %-15s %s\n' "$img" "$cve" "NO RUNNING POD USES THIS IMAGE"; return; }
  while read -r pod c; do
    v=$(kubectl -n $NS exec "$pod" -c "$c" -- "$@" </dev/null 2>/dev/null | tr -d '\r' | tail -1)
    verdict "$img" "$cve" "$pkg" "$v" "$req"
  done <<< "$found"
}

printf '%-22s %-15s %-15s %-26s %-26s %s\n' IMAGE CVE PACKAGE INSTALLED REQUIRED RESULT
check ide-eks:0.6          CVE-2026-43042 linux-libc-dev 6.8.0-151.151           dpkg-query -W -f='${Version}\n' linux-libc-dev
check mlflow:v10           CVE-2026-99362 kernel-headers 4.18.0-553.190.1.el8_10 rpm -q --qf '%{VERSION}-%{RELEASE}\n' kernel-headers
check mlflow:v10           CVE-2026-52910 kernel-headers 4.18.0-553.197.1.el8_10 rpm -q --qf '%{VERSION}-%{RELEASE}\n' kernel-headers
check pgadmin4:v3.1-fix2   CVE-2026-96760 authlib        1.9.0                   python -c 'from importlib.metadata import version; print(version("authlib"))'
check postgres-chsbc:17.12 CVE-2026-6460  postgresql-17  17.12-0+deb13u1         dpkg-query -W -f='${Version}\n' postgresql-17

# init-frontend is an init container that has already finished, so check its image in a temporary pod
T=cve-check-$$
kubectl -n $NS run $T --image=$REG/init-frontend:v5 --restart=Never --annotations=sidecar.istio.io/inject=false \
  --command -- rpm -q --qf 'VER %{NAME} %{VERSION}-%{RELEASE}\n' curl libcurl >/dev/null
for i in $(seq 30); do
  case $(kubectl -n $NS get pod $T -o jsonpath='{.status.phase}') in Succeeded|Failed) break;; esac; sleep 2
done
OUT=$(kubectl -n $NS logs $T 2>/dev/null)
kubectl -n $NS delete pod $T --wait=false >/dev/null
for p in curl libcurl; do
  verdict init-frontend:v5 CVE-2026-11856 $p "$(echo "$OUT" | awk -v p=$p '$1=="VER" && $2==p {print $3}')" 7.61.1-34.el8_10.18
done
echo "$LIST" | grep -q "$REG/init-frontend:v5$" || echo "WARNING: no pod in $NS uses init-frontend:v5"

echo; echo "== Pods in any namespace still using an old image"
kubectl get pods -A -o go-template='{{range .items}}{{$p:=.metadata.name}}{{$n:=.metadata.namespace}}{{range .spec.containers}}{{$n}} {{$p}} {{.image}}{{"\n"}}{{end}}{{range .spec.initContainers}}{{$n}} {{$p}} {{.image}} (init){{"\n"}}{{end}}{{end}}' \
 | grep -E '/(ide-eks:0\.5|mlflow:v9|init-frontend:v4|pgadmin4:v3\.1-fix1|postgres-chsbc:17\.11)( |$)' || echo "none"
