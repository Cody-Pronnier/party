class_name Cosmetics
extends RefCounted
## Catalogue des cosmétiques : chapeaux, traînées et montures de la joute.
##
## Chaque objet a une clé de traduction (nom) et, s'il n'est pas offert d'emblée, le succès
## ([Achievements]) qui le débloque. Le joueur choisit dans la garde-robe ; ses choix sont
## retenus dans les paramètres et voyagent avec son [PlayerInfo] (hat, trail, mount).
## Le visuel est construit en code : [HatFactory], [CosmeticTrail], [PolarBear] (species).

enum Kind { HAT, TRAIL, MOUNT }

enum Hat { NONE, PARTY, BEANIE, TOP_HAT, CROWN, PROPELLER, VIKING, HALO, CHEF, SAILOR, FLOWER, VISOR, JESTER }
enum Trail { NONE, DUST, CONFETTI, SPARKLES, BUBBLES, RAINBOW, WISPS }
enum Mount { POLAR_BEAR, PANDA, PENGUIN }

const HATS: Array[Dictionary] = [
	{ "key": &"HAT_NONE", "unlock": &"" },
	{ "key": &"HAT_PARTY", "unlock": &"" },
	{ "key": &"HAT_BEANIE", "unlock": &"" },
	{ "key": &"HAT_TOP_HAT", "unlock": &"ACH_FIRST_WIN" },
	{ "key": &"HAT_CROWN", "unlock": &"ACH_CHAMPION" },
	{ "key": &"HAT_PROPELLER", "unlock": &"ACH_PARTY_ANIMAL" },
	{ "key": &"HAT_VIKING", "unlock": &"ACH_BOMBER" },
	{ "key": &"HAT_HALO", "unlock": &"ACH_POLTERGEIST" },
	{ "key": &"HAT_CHEF", "unlock": &"ACH_QUIZ_BRAIN" },
	{ "key": &"HAT_SAILOR", "unlock": &"ACH_TIDE_CLIMBER" },
	{ "key": &"HAT_FLOWER", "unlock": &"ACH_TOURIST" },
	{ "key": &"HAT_VISOR", "unlock": &"ACH_GOLF_SNIPER" },
	{ "key": &"HAT_JESTER", "unlock": &"ACH_CONFETTI" },
]
const TRAILS: Array[Dictionary] = [
	{ "key": &"TRAIL_NONE", "unlock": &"" },
	{ "key": &"TRAIL_DUST", "unlock": &"" },
	{ "key": &"TRAIL_CONFETTI", "unlock": &"ACH_FIRST_WIN" },
	{ "key": &"TRAIL_SPARKLES", "unlock": &"ACH_PARTY_ANIMAL" },
	{ "key": &"TRAIL_BUBBLES", "unlock": &"ACH_TIDE_CLIMBER" },
	{ "key": &"TRAIL_RAINBOW", "unlock": &"ACH_CHAMPION" },
	{ "key": &"TRAIL_WISPS", "unlock": &"ACH_POLTERGEIST" },
]
const MOUNTS: Array[Dictionary] = [
	{ "key": &"MOUNT_POLAR_BEAR", "unlock": &"" },
	{ "key": &"MOUNT_PANDA", "unlock": &"ACH_FIRST_WIN" },
	{ "key": &"MOUNT_PENGUIN", "unlock": &"ACH_JOUST_UNTOUCHED" },
]


static func items(kind: Kind) -> Array[Dictionary]:
	match kind:
		Kind.TRAIL:
			return TRAILS
		Kind.MOUNT:
			return MOUNTS
	return HATS


static func count(kind: Kind) -> int:
	return items(kind).size()


## Indice ramené dans les bornes (0 si invalide : données réseau ou paramètres anciens).
static func clamp_index(kind: Kind, index: int) -> int:
	return index if index >= 0 and index < count(kind) else 0


static func name_key(kind: Kind, index: int) -> StringName:
	return items(kind)[clamp_index(kind, index)].key


## Succès qui débloque l'objet ([code]&""[/code] : offert).
static func unlock_of(kind: Kind, index: int) -> StringName:
	return items(kind)[clamp_index(kind, index)].unlock


## Objets débloqués par le succès [param achievement] : [[Kind, indice], …].
static func rewards_of(achievement: StringName) -> Array[Array]:
	var result: Array[Array] = []
	for kind: Kind in [Kind.HAT, Kind.TRAIL, Kind.MOUNT]:
		var list := items(kind)
		for index in list.size():
			if list[index].unlock == achievement:
				result.append([kind, index])
	return result
