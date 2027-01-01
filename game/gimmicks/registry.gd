class_name GimmickRegistry
extends RefCounted
## The 50 gimmick characters (docs/characters.md): id -> category script, Japanese name, body colour.

const FILES := ["bounce", "ride", "footing", "listen", "mimic", "breaker", "chase", "body", "field", "odd"]
## Five per category, in the order of FILES.
const LIST := [
	["spring_frog", "バネガエル"], ["balloon_pig", "ふうせんブタ"], ["sneeze_elephant", "くしゃみゾウ"], ["seesaw_man", "シーソーおじさん"], ["cannon_penguin", "大砲ペンギン"],
	["slow_turtle", "のんびりガメ"], ["ferry_whale", "往復クジラ"], ["sleepy_donkey", "居眠りロバ"], ["hanging_bat", "ぶら下がりコウモリ"], ["rolling_armadillo", "転がりアルマジロ"],
	["ladder_giraffe", "はしごキリン"], ["stacked_daruma", "積みだるま"], ["bridge_snake", "橋わたしヘビ"], ["freeze_goldfish", "凍る金魚"], ["shy_hedgehog", "こわがりハリネズミ"],
	["sleeping_dog", "寝ている番犬"], ["shy_flower", "恥ずかしがり花"], ["choir_frog", "合唱カエル"], ["big_ear_owl", "耳の大きいフクロウ"], ["sleeping_sumo", "爆睡力士"],
	["mimic_parrot", "まねオウム"], ["contrary_monkey", "あまのじゃくザル"], ["shadow_clone", "かげ分身"], ["marching_duck", "行進アヒル"], ["daruma_watcher", "だるまさん"],
	["charging_boar", "突進イノシシ"], ["digging_mole", "穴掘りモグラ"], ["strong_ant", "力持ちアリ"], ["hungry_goat", "食いしんぼうヤギ"], ["fire_octopus", "火消しタコ"],
	["thief_cat", "泥棒ネコ"], ["lost_chick", "迷子のヒヨコ"], ["pushy_rooster", "催促ニワトリ"], ["shy_ghost", "照れ屋のおばけ"], ["tag_boy", "鬼ごっこ少年"],
	["shrink_doctor", "ちぢみキノコ博士"], ["gravity_clown", "重力ピエロ"], ["hasty_clock", "せっかち時計"], ["heavy_jizo", "おもり地蔵"], ["swap_witch", "逆さ言葉の魔女"],
	["fan_lady", "扇風機おばさん"], ["rain_maker", "雨ふらし"], ["electric_eel", "電気係ウナギ"], ["signal_robot", "信号ロボ"], ["conductor", "指揮者"],
	["toll_keeper", "通行料の門番"], ["mail_pigeon", "郵便ハト"], ["lying_sign", "うそつき看板"], ["photographer", "写真屋"], ["giant_catfish", "丸のみ大ナマズ"],
]


static func ids() -> Array[String]:
	var out: Array[String] = []
	for e in LIST:
		out.append(e[0])
	return out


static func index_of(id: String) -> int:
	for i in LIST.size():
		if LIST[i][0] == id:
			return i
	return -1


static func has(id: String) -> bool:
	return index_of(id) >= 0


static func title(id: String) -> String:
	var i := index_of(id)
	return LIST[i][1] if i >= 0 else id


static func create(id: String) -> Gimmick:
	var i := index_of(id)
	if i < 0:
		return null
	return load("res://game/gimmicks/%s.gd" % FILES[i / 5]).new()
