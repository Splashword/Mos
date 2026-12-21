# Notre version de Mos

Copie modifiée de [Caldis/Mos](https://github.com/Caldis/Mos) (défilement fluide sur Mac). Le `README.md` est celui de l'auteur.

- **Version :** 4.4.1-cran.1 (build 20261221.1), basée sur la 4.4.1 officielle
- **Branche :** `essai-un-cran-un-pas`
- **Version précédente :** `feat/upstream-line-compat` (Gemini, 28/11/2026), affichée « 4.3.0 »

## Cahier des charges

1. **Partout (Safari, Discord…)** : défilement fluide, exactement comme le Mos officiel.
2. **Dans les jeux, Blender et le streaming** : un cran de molette donne **un pas**, **tout de suite**, **dans le bon sens**.
   - tourner lentement ou vite ne change pas la taille du pas ;
   - rien ne continue après l'arrêt de la molette ;
   - un cran en sens inverse n'est jamais perdu.
3. **Rester petit** : le moins de lignes possible dans les fichiers de l'auteur, pour suivre ses mises à jour.

Applications concernées : Blender, League of Legends (en partie), Boosteroid, GeForce NOW, Shadow, Moonlight, Parsec. La liste est en haut de `Mos/ScrollCore/ScrollNotchPassthrough.swift`.

## Réglages utiles

- **Aller plus vite dans une de ces applis :** Applications → l'appli → ne plus hériter → Vitesse. Vitesse 3 = 3 lignes par cran. La vitesse générale n'y compte pas. Blender fait toujours un pas par cran, quelle que soit la vitesse.
- **Désactiver le mode pour une appli :** même endroit, couper le lissage. La molette de macOS passe alors telle quelle.

## Compiler

Sans Xcode sur le Mac : pousser la branche, GitHub Actions (`macos-build.yml`) lance les tests et fabrique `Mos.app`. L'appli n'est pas signée par un compte Apple : après un remplacement, macOS peut redemander l'autorisation Accessibilité.

## Choix et pistes rejetées

- **Lisser puis reconstituer des lignes** (Claude 04/11, corrigé par Gemini 28/11) : abandonné. En simulation, un cran arrivait 60 à 120 ms plus tard, ça continuait jusqu'à 0,45 s après une rotation rapide, et un cran inverse pouvait se perdre ou partir dans l'ancien sens.
- **Couper simplement le lissage** : rejeté. macOS accélère la molette ; un cran lent peut ne valoir que 0,1 ligne.
- **Garder l'accélération de macOS** : rejeté, c'est contraire à « un cran, un pas ».
- **Partir du code en cours de l'auteur** : rejeté pour l'instant, il réécrit les réglages par application. On suit ses versions publiées.
