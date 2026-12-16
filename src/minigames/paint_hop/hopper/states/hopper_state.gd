class_name HopperState
extends State
## Base des états d'un [PaintHopper] (simulés par le serveur uniquement).

var hopper: PaintHopper:
	get:
		return owner as PaintHopper
