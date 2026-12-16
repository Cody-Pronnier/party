class_name EchoRunnerState
extends State
## Base des états d'un [EchoRunner] (simulés par le serveur uniquement).

var runner: EchoRunner:
	get:
		return owner as EchoRunner
