# Arxius ocults: disseny aprovat (28-12-2026)

**Per què:** `~/` i l'arrel de les carpetes de treball acumulen ocults que ningú no sap de què són ni si es poden esborrar.

**Què fa:** la pestanya «Ocults» diu, de cada un, l'etiqueta (memòria cau, claus, configuració, dades, eina, resta, desconegut), si es pot eliminar i per què, els processos que l'usen, els projectes amb la prova que ho demostra, la mida, l'últim canvi i el creixement.

**Què no fa:** esborrar. No hi ha botó ni hi entra el pilot automàtic. Seria una segona fase, amb proteccions pròpies.

**Regles:**
- Només el catàleg pot dir «Es pot eliminar». El que no hi és, mai.
- Un nom de clau a dins d'una carpeta que podria sortir verda la fa passar a «No tocar».
- Si un procés l'usa, el que era verd passa a «Ara no».
- De les claus se'n mira el nom, mai el contingut.
- Un projecte només hi surt amb una prova: lockfile, versió de Gradle o enllaç simbòlic.
- Les mides es mesuren un cop al dia, a prioritat mínima, i es guarden 90 dies.

**Camins considerats:** catàleg de regles a l'app (triat: previsible i local); endevinar-ho pel nom o l'antiguitat (poc segur); preguntar-ho a una IA (enviaria dades fora).

**Peces:** `Hidden.swift` (catàleg, vincles, mides), `HiddenView.swift` (pestanya), `SelfTestHidden.swift` (proves) i `--hidden` (informe al terminal).
