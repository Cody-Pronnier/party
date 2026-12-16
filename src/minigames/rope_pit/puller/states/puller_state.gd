class_name PullerState
extends State
## Base des états d'un [RopePuller] (simulés par le serveur uniquement).

var puller: RopePuller:
	get:
		return owner as RopePuller
