class_name RunnerState
extends State
## Base des états d'un [BlastRunner] (simulés par le serveur uniquement).

var runner: BlastRunner:
	get:
		return owner as BlastRunner
