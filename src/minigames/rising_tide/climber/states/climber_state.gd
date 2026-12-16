class_name ClimberState
extends State
## Base des états d'un [TideClimber] (simulés par le serveur uniquement).

var climber: TideClimber:
	get:
		return owner as TideClimber
