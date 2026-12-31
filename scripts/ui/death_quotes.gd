class_name DeathQuotes
extends RefCounted
## Curated pool of famous death quotes (real & fictional) with zero speaker attribution.
## Uses a session-persistent non-repeating shuffle bag across room reloads.

const QUOTES: PackedStringArray = [
	"Men fear death, as children fear to go in the dark.",
	"Do not go gentle into that good night. Rage, rage against the dying of the light.",
	"Cowards die many times before their deaths; the valiant never taste of death but once.",
	"The rest is silence.",
	"To die, to sleep — to sleep, perchance to dream.",
	"Death smiles at us all; all a man can do is smile back.",
	"It is not death that a man should fear, but he should fear never beginning to live.",
	"Death is the wish of some, the relief of many, and the end of all.",
	"When we exist, death is not; and when death exists, we are not.",
	"Because I could not stop for Death, he kindly stopped for me.",
	"The fear of death follows from the fear of life. A man who lives fully is prepared to die at any time.",
	"I do not fear death. I had been dead for billions of years before I was born, and had not suffered the slightest inconvenience.",
	"To the well-organized mind, death is but the next great adventure.",
	"End? No, the journey doesn't end here. Death is just another path, one that we all must take.",
	"What do we say to the God of Death? Not today.",
	"All those moments will be lost in time, like tears in rain. Time to die.",
	"That is not dead which can eternal lie, and with strange aeons even death may die.",
	"Every man dies. Not every man really lives.",
	"To die will be an awfully big adventure.",
	"Death is lighter than a feather; duty is heavier than a mountain.",
	"For dust you are, and to dust you shall return.",
	"Death is not the opposite of life, but a part of it.",
	"The hour of departure has arrived, and we go our separate ways, I to die, and you to live.",
	"We die only once, and for such a long time.",
	"The boundaries which divide Life from Death are at best shadowy and vague.",
	"No one is actually dead until the ripples they cause in the world die away.",
	"Death is not the greatest loss in life. The greatest loss is what dies inside us while we live.",
	"Life is pleasant. Death is peaceful. It's the transition that's troublesome.",
	"While I thought that I was learning how to live, I have been learning how to die.",
	"At the end of the game, the king and the pawn go back in the same box.",
	"When do you think people die? It's when they are forgotten.",
	"All that lives is designed to end.",
	"Death is only the beginning.",
	"Death is nothing, but to live defeated and inglorious is to die daily.",
	"In the midst of life we are in death.",
	"Death, be not proud, though some have called thee mighty and dreadful, for thou art not so.",
	"Even death is not to be feared by one who has lived wisely.",
	"Death is the dark backing that a mirror needs if we are to see anything.",
	"The life of the dead is placed in the memory of the living.",
	"Death is the mother of beauty.",
	"Dying is easy. Living is harder.",
	"He who does not fear death dies only once.",
	"To live in hearts we leave behind is not to die.",
	"Our dead are never dead to us, until we have forgotten them.",
	"Death is a debt we all must pay.",
	"We all die. The goal isn't to live forever, the goal is to create something that will.",
]

static var _bag: PackedInt32Array = PackedInt32Array()
static var _last_index: int = -1


static func get_quote_count() -> int:
	return QUOTES.size()


static func reset_deck() -> void:
	_bag = PackedInt32Array()
	_last_index = -1


static func next_quote() -> String:
	var total: int = QUOTES.size()
	if total <= 0:
		return ""
	if _bag.is_empty():
		_refill_bag()
	var pick_idx: int = _bag[_bag.size() - 1]
	_bag.resize(_bag.size() - 1)
	_last_index = pick_idx
	return QUOTES[pick_idx]


static func _refill_bag() -> void:
	var total: int = QUOTES.size()
	var order: Array[int] = []
	order.resize(total)
	for i: int in range(total):
		order[i] = i
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for i: int in range(total - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: int = order[i]
		order[i] = order[j]
		order[j] = tmp
	# Pop pulls from the back of _bag, so avoid placing _last_index at the back.
	if total > 1 and order[total - 1] == _last_index:
		var swap_idx: int = rng.randi_range(0, total - 2)
		var tmp_last: int = order[total - 1]
		order[total - 1] = order[swap_idx]
		order[swap_idx] = tmp_last
	_bag = PackedInt32Array(order)
