<p align="center"><img src="assets/icon.png" width="160" alt="Cosmorama"></p>
<h1 align="center">Cosmorama</h1>
<p align="center">Vigila la teva carpeta de treball i allibera l'espai i la memòria<br>que les eines de desenvolupament deixen enrere.</p>
<p align="center"><a href="README.md">English</a></p>

<p align="center"><a href="https://buy.stripe.com/eVq28qdPi7Mh9o56DX24000"><img src="assets/coffee.ca.svg" width="278" alt="Convida'ns a un cafè"></a></p>

<p align="center"><img src="assets/ca/swallow.png" width="860" alt="Un forat negre s'empassa les restes d'uns quants projectes"></p>

Cada projecte és un planeta: com més gran i més vermell, més espai s'hi pot recuperar. En alliberar-lo, un forat negre s'empassa les deixalles.

Segueix l'idioma del Mac: català, castellà, anglès, francès, alemany o japonès, i anglès per a la resta. Al menú Idioma de l'app en pots triar un altre. Les imatges són de les carpetes de prova, i per això les mides són petites.

## Què pot treure

- `node_modules`, `Pods`, `.next`, `.expo`, `.turbo`, `.gradle` i `.cxx`
- Les carpetes `build` d'Android i d'iOS, `.build` de Swift, `target` de Rust i `.dart_tool`
- Els clons que Chrome, Brave i Edge deixen a la carpeta temporal quan es tanquen malament

També pot aturar Metro, servidors web, Gradle, Kotlin i Watchman quan fa estona que no fan res. La pestanya «Agents» també llista el que un agent va obrir fa més d'un dia i ha deixat en marxa, com ara scripts, servidors petits i navegadors sense finestra. També hi surt, sense esperar un dia, el que fa mitja hora que gasta més d'un 20 % d'un nucli i ja no té qui ho va obrir, i al cap de 10 minuts els navegadors sense finestra que impedeixen obrir el teu: macOS els pren per l'app i, en clicar la icona, no s'obre cap finestra. Un botó obre el teu sense aturar res, i si hi ha algú connectat diu qui és. Al cap de dues hores també hi surten els emuladors de Firebase i d'Android i les proves d'Xcode que ja no tenen qui els va obrir. Tot això només ho pots aturar tu, tret dels navegadors sense finestra encallats, que també els atura el pilot automàtic.

Una ordre que només consulta, com `simctl list` o `adb devices`, i que fa 10 minuts que no fa res, es dona per oblidada: la pots aturar tu, el pilot o «Atura processos oblidats».

A la mateixa pestanya, «Gasten CPU ara» mostra què gasta més CPU a tot el Mac, de quin projecte o programa és i si seria segur, delicat o perillós aturar-ho. És només per mirar.

## Què no toca mai

- Una carpeta que no pugui demostrar que es torna a generar. No n'hi ha prou amb el nom: ha de tenir al costat el fitxer que la genera (`package.json`, `Podfile`, `build.gradle`…).
- Res que estigui desat a Git.
- Un projecte amb algun procés que hi treballi, o que hagis marcat amb «No tocar mai».
- El clon de cap navegador obert.
- Processos que treballen o que tenen algú connectat, tret dels navegadors sense finestra encallats que ningú no fa servir.

## Què només treu si ho demanes tu

<p align="center"><img src="assets/ca/choose.png" width="760" alt="Triar quines carpetes d'un projecte es treuen"></p>

- Projectes on has treballat fa poc (14 dies, es pot canviar).
- `node_modules` sense lockfile, carpetes que no són al `.gitignore` i compilacions amb un instal·lador acabat (`.apk`, `.ipa`…).

En obrir un projecte pots triar una per una les carpetes que vols treure.

**Tot es torna a comprovar just abans d'actuar. Durant un minut es pot desfer; després s'esborra del tot, sense passar per la Paperera.**

Les mides són l'espai que recuperaries de veritat: no compta el que es comparteix amb altres carpetes. L'única connexió que fa: quan l'obres o hi tornes, i cada hora mentre és oberta, pregunta a GitHub si hi ha una versió nova, sense enviar res sobre tu, i ho pots desactivar al menú de l'app.

## Arxius ocults

La pestanya «Ocults» recull el que comença amb un punt a la teva carpeta d'usuari i al costat dels projectes: `.gradle`, `.npm`, `.ssh`… De cada un diu:

- Què és: memòria cau, claus, configuració, dades, una eina o una resta.
- Si es pot eliminar, i per què. El que Cosmorama no coneix no surt mai en verd, i el que fa servir un procés tampoc.
- Quins processos el fan servir ara i quins projectes el necessiten, amb la prova: un lockfile, una versió de Gradle o un enllaç. Que no surti cap projecte no vol dir que cap no el faci servir.
- Quant ocupa, mesurat un cop al dia, i quant ha crescut en 30 dies.

És només per mirar: des d'allà no s'esborra res. De les claus no en llegeix mai el contingut, només els noms dels fitxers.

## Pilot automàtic

<p align="center"><img src="assets/ca/autopilot.png" width="860" alt="Projectes com a planetes al voltant d'un forat negre"></p>

Un interruptor, a la finestra i a la barra de menús, que ve apagat. Cada minut mira quins agents (Claude Code, Codex) hi ha oberts i recull el que han deixat els que ja han marxat:

- **Carpetes temporals de sessions tancades.** Al cap d'una hora, el que es pot tornar a generar. Al cap de 3 dies sense canvis, la carpeta sencera.
- **Worktrees a `.claude/worktrees`**, només si no hi ha res sense desar, tots els commits són en alguna branca i no hi ha fitxers propis fora de Git. Les branques es queden.
- **Builds locals d'EAS abandonats** a la carpeta temporal.
- **Compilacions** dels projectes on hi ha treballat algun agent en els últims 14 dies. Mai els seus `node_modules` ni `Pods`.
- **Metro, servidors, Gradle i Kotlin** oblidats, i **ordres de consulta penjades**.
- **Navegadors sense finestra encallats**: fa mitja hora que gasten CPU, o que no fan res i impedeixen obrir el teu, el programa que els va obrir ja no hi és, no hi ha ningú connectat i cap agent obert al projecte. Si no se sap de quin projecte són, només els pots aturar tu.

No toca les sessions obertes ni els projectes amb un agent o un procés a dins. Si no se sap de qui és una carpeta, només la pots treure tu. Desfer una neteja també atura el pilot. L'espera d'una hora es pot canviar a «Regles».

La pestanya «Historial» recull cada neteja: quan, qui l'ha feta, què ha tret i quant ocupava, amb l'espai lliure del disc i la memòria en ús d'abans i de després. També hi surten els processos aturats. Es guarda 90 dies i només al teu Mac.

## Sons

A la pestanya «Agents» pots activar un so per quan un agent acaba i un altre per quan et necessita: un permís o una pregunta. Tots dos venen apagats, i tries quin so vols. Només funcionen amb Claude Code, i mentre Cosmorama és obert.

## Instal·lar

**[Descarrega Cosmorama](https://github.com/Brothapps/cosmorama/releases/latest/download/Cosmorama.dmg)**, obre el fitxer i arrossega Cosmorama a Aplicacions. Cal macOS 14 o posterior, i va tant amb Apple Silicon com amb Intel. Està signada i revisada per Apple.

### Compila-la tu

Es fa amb una sola ordre. Cal macOS 14 o posterior i les eines de Swift (`xcode-select --install`).

```bash
git clone https://github.com/Brothapps/cosmorama.git
cd cosmorama
./build.sh          # crea dist/Cosmorama.app
```

Després, arrossega `dist/Cosmorama.app` a Aplicacions.

## Límits

- Un editor obert sense cap procés ni fitxer obert dins del projecte no es detecta com a ús.
- El temps de repòs dels processos es compta mentre l'app és oberta.

## Desenvolupament

```bash
A=dist/Cosmorama.app/Contents/MacOS/Cosmorama
$A --report ~/projectes                             # què faria, sense tocar res
$A --hidden --sizes ~/projectes                    # arxius ocults, sense tocar res
mkdir /tmp/cosmo-prova && $A --selftest /tmp/cosmo-prova
```

## Altres apps de la família

- [Panorama](https://github.com/Brothapps/panorama): el teu disc com un món que pots sobrevolar
- [Diorama](https://github.com/Brothapps/diorama): l'Escriptori net amb un clic
- [Sonorama](https://github.com/Brothapps/sonorama): el volum de cada app per separat
- [Botview](https://github.com/Brothapps/botview): què fan els teus agents de programació

## Col·laborar

S'accepten incidències i pull requests.

## Llicència

[MIT](LICENSE)
