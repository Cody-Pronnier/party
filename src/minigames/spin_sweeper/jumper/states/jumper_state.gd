class_name JumperState
extends State
## Base des états d'un [SweepJumper] (simulés par le serveur uniquement).

var jumper: SweepJumper:
	get:
		return owner as SweepJumper
