# Monitor beban daemon sendiri (CPU dalam persepuluh persen, RSS dalam KB). Dibaca tiap ~60 siklus tanpa proses tambahan kecuali date.
SELFCPU=0; SELFRSS=0; SELF_T0=0; SELF_C0=0
self_tick() {
  { read -r s1 s2 s3 s4 s5 s6 s7 s8 s9 s10 s11 s12 s13 su_ ss_ _ < /proc/$$/stat; } 2>/dev/null || return 0
  case "$su_$ss_" in ''|*[!0-9]*) return 0;; esac
  _sn=$(date +%s); _st=$((su_+ss_))
  if [ "$SELF_T0" -gt 0 ] && [ "$_sn" -gt "$SELF_T0" ]; then SELFCPU=$(( (_st-SELF_C0)*10/(_sn-SELF_T0) )); fi
  SELF_T0=$_sn; SELF_C0=$_st
  { while read -r k_ v_ _; do [ "$k_" = VmRSS: ] && { SELFRSS=$v_; break; }; done < /proc/$$/status; } 2>/dev/null
  return 0
}
