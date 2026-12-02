extends Node
## Headless integration test for LinguaPinas.
## Run:  godot --headless --path . res://tests/test_runner.tscn
## Uses a separate database file so real player data is untouched.

const TEST_DB := "user://linguapinas_test.db"

var failures := 0
var checks := 0


func _ready() -> void:
	if has_meta("is_runner"):
		_run.call_deferred()
		return
	# Run from a copy attached to the root so the game's scene changes
	# (which replace this scene) don't free the test.
	var runner := Node.new()
	runner.set_meta("is_runner", true)
	runner.set_script(get_script())
	get_tree().root.add_child.call_deferred(runner)


func check(condition: bool, what: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL: ", what)


func _run() -> void:
	GuidePages.enabled = false  # pop-ups would cover the screens the tests click
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DB))
	check(DB.open(TEST_DB), "database opens")
	_test_seed()
	_test_accounts()
	_test_quiz_generation()
	_test_progression()
	await _test_spirit()
	await _test_screens()
	await _test_back_navigation()
	await _test_back_button_clicks()
	await _test_delete_player()
	await _test_battle_stage()
	await _test_culture()
	await _test_reward_economy()
	_test_pronunciation_and_grammar()
	await _test_new_screens()
	await _test_tutorial()
	await _test_pearls()
	await _test_spirits()
	await _test_guide_pages()
	await _test_play_quiz_through_ui()
	await _test_easy_touch()
	await _test_save_when_locked()
	await _test_playtime()
	await _test_progress_across_islands()
	await _test_tutorial_language()
	await _test_quality()
	DB.close()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DB))
	print("%d checks, %d failures" % [checks, failures])
	print("ALL TESTS PASSED" if failures == 0 else "TESTS FAILED")
	get_tree().quit(1 if failures > 0 else 0)
	queue_free()


func _test_seed() -> void:
	check(DB.get_regions().size() == 3, "3 regions")
	var total := 0
	for r in DB.get_regions():
		var langs := DB.get_languages(r.code)
		check(langs.size() == 10, "10 languages in %s" % r.code)
		total += langs.size()
	check(total == 30, "30 languages")
	check(DB.get_playable_languages().size() == 10, "10 playable languages")
	check(DB.get_culture_items().size() > 10, "culture items seeded")
	check(DB.get_stories().size() == 4, "4 stories")
	# Re-opening must not duplicate content.
	var words_before := DB.get_words("tl").size()
	DB.open(TEST_DB)
	check(DB.get_words("tl").size() == words_before, "re-open does not duplicate words")


func _test_accounts() -> void:
	var r := DB.register_user("juan", "secret1", "Juan")
	check(r.ok, "register juan")
	check(not DB.register_user("JUAN", "x12345").ok, "usernames are case-insensitive unique")
	check(not DB.register_user("a", "secret1").ok, "short name rejected")
	check(not DB.register_user("bad!name", "secret1").ok, "name with symbols rejected")
	check(not DB.register_user("maria", "123").ok, "short password rejected")
	var guest := DB.register_user("Ana  Dela Cruz", "", "", "girl")
	check(guest.ok and guest.user.username == "Ana Dela Cruz", "name with spaces, no password")
	check(guest.ok and guest.user.avatar == "girl" and int(guest.user.has_password) == 0, "avatar and passwordless flag")
	check(DB.login_user("ana dela cruz", "").ok, "passwordless login")
	check(not DB.login_user("juan", "").ok, "password required when set")
	check(DB.get_users().size() == 2, "saved player list")
	check(DB.login_user("juan", "secret1").ok, "login ok")
	check(not DB.login_user("juan", "wrong").ok, "wrong password rejected")
	check(not DB.login_user("nobody", "secret1").ok, "unknown user rejected")
	check(DB.register_user("maria", "secret2", "Maria").ok, "register maria")


func _test_quiz_generation() -> void:
	for lang in DB.get_playable_languages():
		for d in [1, 2, 3]:
			var qs := Game.build_quiz(lang.code, d)
			check(qs.size() >= 4, "%s difficulty %d has questions (%d)" % [lang.code, d, qs.size()])
			check(qs.size() <= Game.QUESTIONS_PER_QUIZ, "quiz length capped")
			for q in qs:
				check(Game.check_answer(q, q.answer), "%s answer accepted: %s" % [lang.code, q.prompt])
				match q.type:
					"choice":
						check(q.answer in q.options, "answer among options: %s" % q.prompt)
						check(q.options.size() >= 2, "at least 2 options: %s" % q.prompt)
					"build":
						for t in q.answer.split(" ", false):
							check(t in q.tokens, "tile present for %s" % t)
		for c in DB.get_categories(lang.code):
			check(Game.build_quiz(lang.code, 1, c.code).size() > 0, "%s category %s quiz" % [lang.code, c.code])
	check(Game.check_answer({"type": "typed", "answer": "Ina'"}, "  ina "), "typed answers are lenient")


func _test_progression() -> void:
	var uid: int = DB.login_user("juan", "secret1").user.id
	check(not DB.is_difficulty_unlocked(uid, "tl", 2), "medium locked at start")
	DB.record_quiz(uid, "tl", 1, "", 50, 5, 10, 0, false)
	check(not DB.is_difficulty_unlocked(uid, "tl", 2), "failed quiz does not unlock")
	DB.record_quiz(uid, "tl", 1, "numbers", 80, 3, 3, 5, true)
	check(not DB.is_difficulty_unlocked(uid, "tl", 2), "category practice does not unlock")
	DB.record_quiz(uid, "tl", 1, "", 120, 9, 10, 4, true)
	check(DB.is_difficulty_unlocked(uid, "tl", 2), "medium unlocked after easy")
	DB.record_quiz(uid, "tl", 1, "", 90, 8, 10, 3, true)
	check(DB.get_progress(uid, "tl")[1].best_score == 120, "best score kept")
	DB.record_quiz(uid, "tl", 2, "", 200, 9, 10, 4, true)
	var s := DB.record_quiz(uid, "tl", 3, "", 300, 9, 10, 4, true)
	check(s.new_badges.is_empty() and DB.get_restored_cores(uid).is_empty(), "one language does not light the Luzon Pearl")
	check(DB.get_pearl_progress(uid, "luzon") == {"mastered": 1, "total": 4}, "Luzon pearl progress 1/4")
	DB.record_quiz(uid, "ceb", 1, "", 100, 9, 10, 4, true)
	DB.record_quiz(uid, "ceb", 2, "", 100, 9, 10, 4, true)
	DB.record_quiz(uid, "ceb", 3, "", 100, 9, 10, 4, true)
	DB.record_quiz(uid, "cbk", 1, "", 100, 9, 10, 4, true)
	DB.record_quiz(uid, "cbk", 2, "", 100, 9, 10, 4, true)
	s = DB.record_quiz(uid, "cbk", 3, "", 100, 9, 10, 4, true)
	check(s.new_badges.is_empty(), "no pearl lit yet")
	var rewards := DB.get_rewards(uid)
	# First clears pay in full; category practice (3 -> 2) and replays (8 -> 4) pay half.
	check(rewards.word_fragment == 2 + 9 + 4 + 9 + 9, "word fragments counted (%d)" % rewards.word_fragment)
	check(DB.get_badges(uid).is_empty(), "no badges yet")
	var maria: int = DB.login_user("maria", "secret2").user.id
	DB.record_quiz(maria, "hil", 1, "", 150, 10, 10, 5, true)
	var board := DB.get_leaderboard()
	check(board.size() == 2 and board[0].display_name == "Juan", "leaderboard ordered")
	DB.add_playtime(uid, 125)
	check(int(DB.get_user(uid).playtime) == 125, "playtime saved")
	check(DB.get_last_language(uid).code == "cbk", "last language")
	check(int(board[0].total_score) == 120 + 200 + 300 + 600, "juan total score")
	var visayas := DB.get_leaderboard(20, "visayas")
	check(visayas.size() == 2 and int(visayas[0].total_score) == 300, "region leaderboard")


func _test_spirit() -> void:
	var r: Dictionary = await Spirit.translate("tl", "salamat", "to_english")
	check(r.source == "dictionary" and r.text == "Thank you", "dictionary translation")
	r = await Spirit.translate("ceb", "Thank you very much", "from_english")
	check(r.text == "Daghang salamat.", "english -> cebuano sentence")
	r = await Spirit.translate("tl", "tubig isda", "to_english")
	check(r.source in ["gloss", "marian"], "unknown phrase falls back (%s)" % r.source)
	if r.source == "gloss":
		check(r.text == "Water Fish", "gloss text (%s)" % r.text)


func _frames(n := 3) -> void:
	for i in n:
		await get_tree().process_frame


func _test_screens() -> void:
	Game.user = DB.login_user("juan", "secret1").user
	Game.region_code = "visayas"
	Game.language_code = "tl"
	Game.difficulty = 2
	Game.last_result = {"passed": true, "score": 100, "correct": 8, "total": 10, "hearts": 3,
		"summary": {"new_badges": ["core_luzon"], "reward_kind": "phrase_crystal", "reward_amount": 8, "counts": true}}
	for screen in Game.SCENES:
		Game.goto(screen)
		await _frames()
		var current := get_tree().current_scene
		check(current != null and current.scene_file_path == Game.SCENES[screen], "screen %s loads" % screen)
		check(current != null and current.get_child_count() > 0, "screen %s builds its UI" % screen)


func _scene_is(screen: String) -> bool:
	var cur := get_tree().current_scene
	return cur != null and cur.scene_file_path == Game.SCENES[screen]


func _test_back_navigation() -> void:
	Game.last_result.summary.new_badges = []  # no pearl animation in the way
	# Every screen except the title has a back target, and pressing it
	# (back button, Esc or Android back all call handle_back) opens a screen.
	for screen in Game.SCENES:
		Game.history.clear()
		Game.goto(screen)
		await _frames()
		if screen == "title":
			check(Game.back_action == null, "title has no back target")
			continue
		check(Game.back_action != null, "screen %s has a back button" % screen)
		Game.handle_back()
		await _frames()
		var cur := get_tree().current_scene
		check(cur != null and cur.scene_file_path != Game.SCENES[screen] or screen == "map",
			"back from %s leaves the screen" % screen)
	# Fixed targets along the learning path.
	var expected := {"menu": "title", "new_game": "menu", "continue": "menu", "map": "menu",
		"island": "map", "language": "island", "difficulty": "language", "lesson": "difficulty",
		"quiz": "difficulty", "results": "difficulty"}
	for screen in expected:
		Game.goto(screen)
		await _frames()
		Game.handle_back()
		await _frames()
		check(_scene_is(expected[screen]), "back from %s goes to %s" % [screen, expected[screen]])
	# Shared screens return to wherever they were opened from.
	Game.goto("results")
	await _frames()
	Game.goto("leaderboard")
	await _frames()
	Game.goto("profile")
	await _frames()
	Game.goto("gallery")
	await _frames()
	for want in ["profile", "leaderboard", "results"]:
		Game.handle_back()
		await _frames()
		check(_scene_is(want), "history back reaches %s" % want)
	# Settings goes back to where it was opened.
	Game.goto("island")
	await _frames()
	Game.open_settings("island")
	await _frames()
	Game.handle_back()
	await _frames()
	check(_scene_is("island"), "settings back returns to island")
	# The back key closes a pop-up before leaving the screen.
	Game.region_code = "luzon"
	Game.goto("language")
	await _frames()
	get_tree().current_scene._show_map("luzon")
	await _frames()
	Game.handle_back()
	await _frames()
	check(_scene_is("language") and Game.overlays.is_empty(), "back closes the map pop-up first")
	# The island map previews a region's language map on hover.
	Game.goto("map")
	await _frames()
	var map := get_tree().current_scene
	map.find_child("visayas", true, false).mouse_entered.emit()
	await _frames()
	check(map._preview.visible and map._preview_map.texture == UI.tex.lang_map_visayas, "hover shows the Visayas map")
	check(map._preview.size.x > 600 and map._preview_map.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS,
		"the preview is large and drawn smoothly")
	check(map._preview.scale == Vector2.ONE and map._preview.modulate.a == 1.0, "the preview opens solid and unzoomed (no blur)")
	var names: Array = map._preview_list.find_children("*", "Label", true, false).map(func(l): return l.text)
	check(names.has("1. Cebuano") and names.has("10. Porohanon") and names.has("Aklan Province"),
		"the preview lists the island's languages and where they are spoken")
	map.find_child("visayas", true, false).mouse_exited.emit()
	await _frames(20)
	check(not map._preview.visible, "preview hides after hover ends")


func _swipe_mouse(from: Vector2, to: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = from
	e.global_position = from
	get_viewport().push_input(e, true)
	await _frames(1)
	for i in 10:
		var m := InputEventMouseMotion.new()
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		m.position = from.lerp(to, (i + 1) / 10.0)
		m.global_position = m.position
		get_viewport().push_input(m, true)
		await _frames(1)
	var r := InputEventMouseButton.new()
	r.button_index = MOUSE_BUTTON_LEFT
	r.pressed = false
	r.position = to
	r.global_position = to
	get_viewport().push_input(r, true)
	await _frames(2)


func _swipe_touch(from: Vector2, to: Vector2) -> void:
	var t := InputEventScreenTouch.new()
	t.pressed = true
	t.position = from
	get_viewport().push_input(t, true)
	await _frames(1)
	for i in 10:
		var d := InputEventScreenDrag.new()
		d.position = from.lerp(to, (i + 1) / 10.0)
		d.relative = (to - from) / 10.0
		get_viewport().push_input(d, true)
		await _frames(1)
	var u := InputEventScreenTouch.new()
	u.pressed = false
	u.position = to
	get_viewport().push_input(u, true)
	await _frames(2)


## Clicks a control like a player would (mouse press + release at its centre).
func _click(c: Control) -> void:
	# Scroll the control into view first, like a player would.
	var p := c.get_parent()
	while p != null and not p is ScrollContainer:
		p = p.get_parent()
	if p is ScrollContainer:
		p.ensure_control_visible(c)
		await _frames(2)
	var pos := c.get_global_rect().get_center()
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = pos
		e.global_position = pos
		get_viewport().push_input(e, true)
		await _frames(1)


func _back_button() -> TextureButton:
	for n in get_tree().current_scene.find_children("*", "TextureButton", true, false):
		if n.texture_normal == UI.tex.back:
			return n
	return null


func _test_back_button_clicks() -> void:
	# The on-screen back button must actually receive the click on every
	# screen that has one (a full-screen container on top would block it).
	var expected := {"menu": "title", "new_game": "menu", "continue": "menu", "settings": "map",
		"map": "menu", "island": "map", "language": "island", "difficulty": "language",
		"gallery": "map", "profile": "map", "leaderboard": "map", "stories": "map", "spirit": "map"}
	Game.region_code = "luzon"
	Game.language_code = "tl"
	Game.difficulty = 1
	for screen in expected:
		Game.history.clear()
		Game.goto("map")
		await _frames()
		if screen == "settings":
			Game.open_settings("map")
		else:
			Game.goto(screen)
		await _frames(4)
		var b := _back_button()
		check(b != null, "%s shows a back button" % screen)
		if b == null:
			continue
		await _click(b)
		await _frames(3)
		check(_scene_is(expected[screen]), "clicking back on %s opens %s" % [screen, expected[screen]])


func _row(uid: int) -> Node:
	return get_tree().current_scene.find_child("player_%d" % uid, true, false)


func _test_delete_player() -> void:
	var sample := DB.register_user("Sample Player", "").user.id as int
	var locked := DB.register_user("Locked Player", "pass1234").user.id as int
	DB.add_reward(sample, "word_fragment", 5)
	DB.record_quiz(sample, "tl", 1, "", 100, 10, 10, 5, true)
	Game.user = {}
	Game.goto("continue")
	await _frames(4)
	check(_row(sample) != null and _row(locked) != null, "continue lists the sample players")

	# One tap on DELETE removes the player straight away.
	await _click(_row(sample).find_child("delete", true, false))
	await _frames(3)
	check(DB.get_user(sample).is_empty(), "sample player deleted")
	for table in ["quiz_attempts", "progress", "rewards", "badges"]:
		var left: int = DB._select("SELECT COUNT(*) AS n FROM %s WHERE user_id = ?;" % table, [sample])[0].n
		check(left == 0, "deleted player's %s removed" % table)
	check(_row(sample) == null, "deleted player leaves the list")

	# No password is asked, even for a player who has one.
	await _click(_row(locked).find_child("delete", true, false))
	await _frames(3)
	check(DB.get_user(locked).is_empty(), "player with a password deleted without it")
	check(_row(locked) == null, "list refreshed")
	check(not DB.delete_user(locked), "deleting a missing player fails cleanly")


func _test_battle_stage() -> void:
	# Every language (playable or not) gets an animated warrior at each level.
	for region in DB.get_regions():
		for lang in DB.get_languages(region.code):
			for level in [1, 2, 3]:
				var st := BattleStage.new()
				add_child(st)
				st.setup(lang.code, level, region.code, "girl")
				var sf := st.enemy.sprite_frames
				check(sf != null and sf.get_frame_count("idle") >= 3 and sf.get_frame_count("attack") >= 3,
					"%s level %d has warrior animations" % [lang.code, level])
				st.queue_free()
	# The quiz shows the duel and reacts to answers.
	Game.user = DB.login_user("juan", "secret1").user
	Game.language_code = "ceb"
	Game.difficulty = 2
	Game.category_code = ""
	Game.goto("quiz")
	await _frames(3)
	var quiz := get_tree().current_scene
	check(quiz.stage != null and quiz.stage.enemy_code == "ceb", "quiz shows the Cebuano warrior")
	quiz._answer(quiz.questions[0].answer)
	await get_tree().create_timer(0.25).timeout
	check(quiz.stage.enemy.animation == "hurt", "right answer hurts the warrior")
	quiz._next()
	await _frames(2)
	quiz._answer("definitely wrong")
	await _frames(2)
	check(quiz.stage.enemy.animation == "attack", "wrong answer makes the warrior attack")
	# Relic hints in the quiz: free hints first, then 1 Relic each, never wasted.
	quiz._next()
	await _frames(2)
	var ruid: int = Game.user_id()
	var have: int = DB.get_rewards(ruid).cultural_relic
	DB.add_reward(ruid, "cultural_relic", 2)
	quiz.hints_left = 0
	var hq: Dictionary = quiz.questions[quiz.index]
	quiz._use_hint()
	check(DB.get_rewards(ruid).cultural_relic == have + 1, "a Relic buys an extra hint in the quiz")
	check(quiz.feedback_label.text.contains("Relic"), "the quiz says a Relic was used")
	check(quiz.hint_label.text.contains("Relic x%d" % (have + 1)), "the quiz shows how many Relics are left")
	for i in 4:
		quiz._use_hint()
	check(not quiz._hint_can_help(hq), "hints run out of things to reveal")
	var left: int = DB.get_rewards(ruid).cultural_relic
	quiz._use_hint()
	check(DB.get_rewards(ruid).cultural_relic == left, "no Relic is spent when the hint can't help")
	quiz._next()
	await _frames(2)
	DB.spend(ruid, {"cultural_relic": DB.get_rewards(ruid).cultural_relic})
	quiz._use_hint()
	check(quiz.feedback_label.text != "" and DB.get_rewards(ruid).cultural_relic == 0, "with no Relics the quiz explains why there's no hint")
	DB.add_reward(ruid, "cultural_relic", have)
	Game.leave_warning = Callable()  # the test leaves the quiz half-way


func _test_culture() -> void:
	var items := DB.get_culture_items()
	check(items.size() >= 40 and items.all(func(c): return c.kind != "Landmark"), "culture items seeded without landmarks (%d)" % items.size())
	for region in DB.get_regions():
		for lang in DB.get_languages(region.code):
			check(items.any(func(c): return c.language_code == lang.code), "%s has a culture item" % lang.code)
	for c in items:
		check(UI.culture_image_path(c).ends_with(".jpg"), "%s has a real photo" % c.title)
	check(Game.hide_name("Sisig comes from Pampanga.", "Sisig") == "_____ comes from Pampanga.", "culture name hidden")
	# The Dinagat cloud rat is crystals-only: clearing levels never reveals it.
	var rat_uid := DB.register_user("ratfan", "").user.id as int
	var rat := "Dinagat Bushy-tailed Cloud Rat"
	check(DB.get_culture_items("mindanao").any(func(c): return c.title == rat and DB.is_crystals_only(c)),
		"cloud rat is a crystals-only Mindanao item")
	for i in 30:
		DB.reveal_culture(rat_uid, "sgd")
	check(not DB.is_culture_unlocked(rat_uid, rat), "clearing levels never reveals the cloud rat")
	check(DB.get_culture_items("mindanao").all(func(c): return c.title == rat or DB.is_culture_unlocked(rat_uid, c.title)),
		"every other Mindanao item can still be revealed")
	check(not DB.unlock_culture(rat_uid, rat).ok, "cloud rat stays locked without crystals")
	DB.add_reward(rat_uid, "phrase_crystal", DB.CULTURE_COST.phrase_crystal)
	check(DB.unlock_culture(rat_uid, rat).ok and DB.get_rewards(rat_uid).phrase_crystal == 0,
		"5 Phrase Crystals unlock the cloud rat")
	# Full quizzes include culture questions; category practice does not.
	for d in [1, 2, 3]:
		var qs := Game.build_quiz("war", d)
		var culture := qs.filter(func(q): return q.kind == "Culture")
		check(culture.size() == Game.CULTURE_QUESTIONS[d], "level %d has %d culture questions" % [d, Game.CULTURE_QUESTIONS[d]])
		check(qs.size() <= Game.QUESTIONS_PER_QUIZ, "level %d quiz size" % d)
		for q in culture:
			check(q.answer in q.options and q.options.size() == 4, "culture question has 4 options with the answer")
			check(not q.answer.to_lower() in q.detail.to_lower(), "culture description hides the answer")
	check(Game.build_quiz("tl", 1, "food").all(func(q): return q.kind != "Culture"), "category practice has no culture questions")
	# The gallery shows pictures once a region is unlocked.
	Game.user = DB.login_user("juan", "secret1").user
	Game.region_code = "visayas"
	Game.goto("gallery")
	await _frames(3)
	var pics := get_tree().current_scene.find_children("*", "TextureRect", true, false).filter(
		func(t): return t.texture != null and t.texture.resource_path.begins_with("res://assets/culture/"))
	check(pics.size() == DB.get_culture_items("visayas").size(), "gallery shows a picture for every Visayas item")
	# Locked items hide their photo (blurred + padlock); only unlocked items show it clearly.
	var lock_uid := DB.register_user("lockfan", "").user.id as int
	Game.user = DB.get_user(lock_uid)
	DB.reveal_culture(lock_uid, "ceb")
	var shown_title: String = DB.get_unlocked_culture(lock_uid)[0]
	Game.goto("gallery")
	await _frames(3)
	var gal := get_tree().current_scene
	var clear_photos := gal.find_children("photo", "TextureRect", true, false)
	var covers := gal.find_children("locked_photo", "TextureRect", true, false)
	check(clear_photos.size() == 1 and covers.size() == DB.get_culture_items("visayas").size() - 1,
		"only the unlocked item shows its photo; the rest are locked")
	check(covers.all(func(c): return c is LockedPhoto and c.material is ShaderMaterial),
		"locked photos are covered (blurred, with a padlock)")
	var rat_card := gal.find_child("culture_" + str(DB.get_culture_items("visayas").filter(
		func(c): return c.title == shown_title)[0].image), true, false)
	check(rat_card != null and rat_card.find_child("photo", true, false) != null, "the level's revealed item shows its photo")
	DB.add_reward(lock_uid, "phrase_crystal", DB.CULTURE_COST.phrase_crystal)
	var buy_btn := gal.find_child("unlock", true, false)
	await _click(buy_btn)
	await _frames(3)
	check(get_tree().current_scene.find_children("photo", "TextureRect", true, false).size() == 2,
		"buying with 5 Phrase Crystals shows the photo")
	Game.user = DB.login_user("juan", "secret1").user


func _test_reward_economy() -> void:
	var uid := DB.register_user("shopper", "").user.id as int
	check(DB.is_language_unlocked(uid, "tl") and DB.is_language_unlocked(uid, "ceb") and DB.is_language_unlocked(uid, "bis"),
		"first language of each island is free")
	check(not DB.is_language_unlocked(uid, "ilo"), "other languages start locked")
	check(not DB.unlock_language(uid, "ilo").ok, "cannot unlock without fragments")
	# A first clear pays in full and reveals a culture item; a replay pays half and reveals nothing.
	var s := DB.record_quiz(uid, "tl", 1, "", 100, 10, 10, 5, true)
	check(s.first_clear and s.reward_amount == 10, "first clear pays 10 fragments")
	check(not s.revealed.is_empty() and s.revealed.language_code == "tl" and DB.is_culture_unlocked(uid, s.revealed.title),
		"first clear reveals a Tagalog culture item")
	s = DB.record_quiz(uid, "tl", 1, "", 100, 10, 10, 5, true)
	check(not s.first_clear and s.reward_amount == 5 and s.revealed.is_empty(), "replay pays half, no reveal")
	s = DB.record_quiz(uid, "tl", 1, "", 100, 10, 10, 5, true)
	check(DB.get_rewards(uid).word_fragment == 20, "20 fragments collected")
	check(DB.unlock_language(uid, "ilo").ok and DB.is_language_unlocked(uid, "ilo"), "Ilocano bought")
	check(DB.get_rewards(uid).word_fragment == 15, "5 fragments spent")
	check(not DB.unlock_language(uid, "pag").ok, "coming-soon languages can't be bought")
	# Culture with crystals, hints with relics.
	var locked := DB.get_culture_items().filter(func(c): return not DB.is_culture_unlocked(uid, c.title))
	check(not DB.unlock_culture(uid, locked[0].title).ok, "culture needs crystals")
	DB.add_reward(uid, "phrase_crystal", 5)
	check(DB.unlock_culture(uid, locked[0].title).ok and DB.get_rewards(uid).phrase_crystal == 0, "culture bought with 5 crystals")
	check(not DB.spend(uid, DB.HINT_COST), "no relic, no extra hint")
	DB.add_reward(uid, "cultural_relic", 1)
	check(DB.spend(uid, DB.HINT_COST) and DB.get_rewards(uid).cultural_relic == 0, "relic spent on a hint")
	# Players from before the shop keep what they earned.
	var old := DB.register_user("veteran", "").user.id as int
	DB._exec("INSERT INTO progress(user_id, language_code, difficulty, completed) VALUES(?, 'war', 1, 1);", [old])
	check(DB.is_language_unlocked(old, "war"), "languages already played stay unlocked")
	DB.sync_culture(old)
	check(DB.get_unlocked_culture(old).size() == 1, "cleared levels give their culture items")
	check(DB.delete_user(uid) and DB.get_unlocked_culture(uid).is_empty(), "deleting a player removes unlocks")


func _test_pronunciation_and_grammar() -> void:
	check(Pronounce.guide("salamat") == "sa·LA·mat", "salamat syllables (%s)" % Pronounce.guide("salamat"))
	check(Pronounce.syllables("pangalan") == ["pa", "nga", "lan"], "ng is one consonant")
	check(Pronounce.syllables("nag-aaral") == ["nag", "a", "a", "ral"], "hyphen and double vowel split")
	check(Pronounce.tips("Gusto ko ng tubig", "tl").any(func(t): return "nang" in t), "ng marker tip")
	var tips := DB.get_tips("tl")
	var r := GrammarChecker.check("Gusto ko ng tubig", "Gusto ko ng tubig.")
	check(r.ok, "correct sentence passes")
	r = GrammarChecker.check("gusto ko tubig", "Gusto ko ng tubig.", tips)
	check(not r.ok and r.issues[0].begins_with("Missing word: \"ng\"") and "Tip:" in r.issues[0], "missing marker found with its tip")
	r = GrammarChecker.check("Gusto ko ng tubg", "Gusto ko ng tubig.")
	check(not r.ok and "Spelling" in r.issues[0], "spelling mistake found")
	r = GrammarChecker.check("Ko gusto ng tubig", "Gusto ko ng tubig.")
	check(not r.ok and "Word order" in r.issues[0], "word order found")
	r = GrammarChecker.check("Gusto ko ang ng tubig", "Gusto ko ng tubig.")
	check(not r.ok and "Extra word" in r.issues[0], "extra word found")
	check(not GrammarChecker.check_free("The cat sleeps", DB.get_sentences("tl")).known, "unknown sentence is not judged")
	for lang in DB.get_playable_languages():
		var qs := Game.grammar_quiz(lang.code)
		check(qs.size() >= 6 and qs.size() <= Game.QUESTIONS_PER_QUIZ, "%s grammar quiz has 6-10 questions (%d)" % [lang.code, qs.size()])
		check(qs.any(func(q): return q.type == "grammar"), "%s grammar quiz has a sentence to write" % lang.code)
		for q in qs:
			if q.type == "choice":
				check(q.answer in q.options and q.options.size() >= 3, "%s grammar options" % lang.code)
			else:
				check(Game.check_answer(q, q.answer), "%s written answer passes the checker" % lang.code)


func _test_new_screens() -> void:
	var uid := DB.register_user("newbie", "").user.id as int
	Game.user = DB.get_user(uid)
	# Language shop: Ilocano is locked; with 5 fragments the UNLOCK button buys it.
	Game.region_code = "luzon"
	Game.goto("language")
	await _frames(3)
	var row := get_tree().current_scene.find_child("locked_ilo", true, false)
	check(row != null and not row.find_child("unlock", true, false).disabled, "Ilocano locked, UNLOCK still tappable")
	# Short of Word Fragments: tapping UNLOCK shows the reminder and spends nothing.
	DB.add_reward(uid, "word_fragment", 2)
	await _click(row.find_child("unlock", true, false))
	await _frames(3)
	var pop := get_tree().current_scene.find_child("ResourcePopup", true, false)
	check(pop != null and _scene_is("language"), "not enough fragments shows the reminder")
	if pop:
		var title_text: String = pop.find_child("title", true, false).text
		check(title_text.contains("Word Fragments"), "reminder names Word Fragments")
		var amounts := pop.find_children("amount", "Label", true, false)
		check(amounts.size() == 2 and amounts[0].text == "2" and amounts[1].text == str(DB.LANGUAGE_COST.word_fragment),
			"reminder shows balance 2 and the cost")
		check(pop.find_child("ok", true, false) != null and pop.find_child("cancel", true, false) != null
			and pop.find_child("close", true, false) != null, "reminder has OK, CANCEL and X")
		await _click(pop.find_child("ok", true, false))
		await _frames(3)
		check(not is_instance_valid(pop) or not pop.is_inside_tree(), "OK closes the reminder")
	check(DB.get_rewards(uid).word_fragment == 2 and not DB.is_language_unlocked(uid, "ilo"),
		"no fragments spent and nothing unlocked when short")
	DB.spend(uid, {"word_fragment": 2})
	Game.language_code = "ilo"
	Game.goto("difficulty")
	await _frames(3)
	check(_scene_is("language"), "a locked language can't be opened")
	DB.add_reward(uid, "word_fragment", 5)
	Game.goto("language")
	await _frames(3)
	await _click(get_tree().current_scene.find_child("locked_ilo", true, false).find_child("unlock", true, false))
	await _frames(3)
	check(_scene_is("difficulty") and DB.is_language_unlocked(uid, "ilo"), "UNLOCK buys the language and opens it")
	check(get_tree().current_scene.find_child("start_grammar", true, false).disabled, "grammar quiz opens after Easy")
	# Results show the revealed culture item.
	DB.record_quiz(uid, "ilo", 1, "", 100, 10, 10, 5, true)
	Game.difficulty = 1
	Game.category_code = ""
	Game.last_result = {"passed": true, "score": 100, "correct": 10, "total": 10, "hearts": 5,
		"summary": DB.record_quiz(uid, "ilo", 2, "", 100, 10, 10, 5, true)}
	Game.goto("results")
	await _frames(3)
	check(get_tree().current_scene.find_child("revealed", true, false) != null, "results show the revealed culture item")
	Game.goto("difficulty")
	await _frames(3)
	check(not get_tree().current_scene.find_child("start_grammar", true, false).disabled, "grammar quiz open after Easy")
	# Grammar quiz through the real quiz screen, with the pronunciation helper.
	Game.category_code = Game.GRAMMAR
	Game.difficulty = DB.MEDIUM
	Game.goto("quiz")
	await _frames(3)
	var quiz := get_tree().current_scene
	check(quiz.questions.all(func(q): return q.kind.begins_with("Grammar")), "grammar quiz screen")
	for i in quiz.questions.size():
		var q: Dictionary = quiz.questions[quiz.index]
		if q.type == "grammar":
			check(not q.answer in quiz.pronunciation_texts(), "pronunciation never shows the answer early")
		quiz._answer(q.answer if i != 0 else "zzz")
		if i == 0 and q.type == "grammar":
			check("Grammar check" in quiz.feedback_label.text, "checker feedback shown")
		if i == 0:
			await _click(quiz.find_child("pronounce", true, false))
			await _frames(2)
			check(quiz.get_node_or_null("PronouncePanel") != null, "Guiding Spirit pronunciation panel opens")
			Game.handle_back()
			await _frames(2)
			check(quiz.get_node_or_null("PronouncePanel") == null, "back key closes the panel")
		quiz._next()
		await _frames(1)
	await _frames(3)
	check(_scene_is("results") and Game.last_result.summary.reward_kind == "phrase_crystal", "grammar quiz pays crystals")
	# Gallery: short of Phrase Crystals, UNLOCK shows the reminder and spends nothing.
	DB.spend(uid, {"phrase_crystal": DB.get_rewards(uid).phrase_crystal})
	Game.region_code = "visayas"
	Game.goto("gallery")
	await _frames(3)
	var count_before := DB.get_unlocked_culture(uid).size()
	await _click(get_tree().current_scene.find_child("unlock", true, false))
	await _frames(3)
	var cpop := get_tree().current_scene.find_child("ResourcePopup", true, false)
	check(cpop != null and cpop.find_child("title", true, false).text.contains("Phrase Crystals"),
		"not enough crystals shows the reminder")
	check(DB.get_unlocked_culture(uid).size() == count_before and DB.get_rewards(uid).phrase_crystal == 0,
		"no crystals spent and nothing unlocked when short")
	if cpop:
		Game.handle_back()
		await _frames(2)
		check(not is_instance_valid(cpop) or not cpop.is_inside_tree(), "back key closes the reminder")
	# Gallery: buy a locked item with crystals.
	DB.add_reward(uid, "phrase_crystal", 5)
	Game.region_code = "visayas"
	Game.goto("gallery")
	await _frames(3)
	var buy := get_tree().current_scene.find_child("unlock", true, false)
	check(buy != null and not buy.disabled, "gallery unlock button on")
	var before := DB.get_unlocked_culture(uid).size()
	await _click(buy)
	await _frames(3)
	check(DB.get_unlocked_culture(uid).size() == before + 1, "gallery unlock buys an item")
	# Phone scrolling: a swipe anywhere (even starting on a button) scrolls the
	# list and never presses the button; the ▲ / ▼ arrows glide too.
	Game.region_code = "luzon"
	Game.goto("gallery")
	await _frames(4)
	var gs := get_tree().current_scene
	var psc: ScrollContainer = gs.find_child("PageScroll", true, false)
	check(psc != null and psc.get_children(true).any(func(c): return c is TouchScroll), "gallery list scrolls by touch")
	var ubtn: Control = null
	for b in gs.find_children("unlock", "Button", true, false):
		if psc.get_global_rect().encloses(b.get_global_rect()):
			ubtn = b
			break
	var unlocked_before := DB.get_unlocked_culture(uid).size()
	var crystals_before: int = DB.get_rewards(uid).phrase_crystal
	if ubtn:
		var p0 := ubtn.get_global_rect().get_center()
		await _swipe_mouse(p0, p0 - Vector2(0, 300))
		check(psc.scroll_vertical >= 250, "mouse swipe on a button scrolls the gallery (%d)" % psc.scroll_vertical)
		check(DB.get_unlocked_culture(uid).size() == unlocked_before and DB.get_rewards(uid).phrase_crystal == crystals_before
			and gs.find_child("ResourcePopup", true, false) == null, "a swipe never presses the button under the finger")
	var top: int = psc.scroll_vertical
	var mid := psc.get_global_rect().get_center()
	await _swipe_touch(mid, mid - Vector2(0, 260))
	check(psc.scroll_vertical >= top + 200, "finger swipe scrolls the gallery")
	await _swipe_touch(mid, mid + Vector2(0, 400))
	await get_tree().create_timer(0.6).timeout
	check(psc.scroll_vertical < top + 200, "swiping down scrolls back up")
	var at := psc.scroll_vertical
	await _click(gs.find_child("scroll_down", true, false))
	await get_tree().create_timer(0.5).timeout
	check(psc.scroll_vertical > at + 100, "the ▼ button scrolls down")
	at = psc.scroll_vertical
	await _click(gs.find_child("scroll_up", true, false))
	await get_tree().create_timer(0.5).timeout
	check(psc.scroll_vertical < at, "the ▲ button scrolls up")
	# A short tap still presses buttons inside the list.
	psc.scroll_vertical = 0
	await _frames(2)
	await _click(gs.find_child("photo_credits", true, false) if gs.find_child("photo_credits", true, false) else gs.find_children("*", "Button", true, false).filter(
		func(b): return b.text == "Visayas")[0])
	await _frames(3)
	check(_scene_is("gallery"), "a tap still works inside the scrolling list")
	# Every lesson (each playable language, each difficulty) scrolls by swipe and has ▲ / ▼.
	var lessons_ok := 0
	var lessons := 0
	for region in DB.get_regions():
		for lang in DB.get_languages(region.code):
			if int(lang.playable) != 1:
				continue
			for d in [1, 2, 3]:
				lessons += 1
				Game.language_code = lang.code
				Game.region_code = region.code
				Game.difficulty = d
				Game.category_code = ""
				Game.goto("lesson")
				await _frames(3)
				var ls := get_tree().current_scene
				var lsc: ScrollContainer = ls.find_child("PageScroll", true, false)
				if _scene_is("lesson") and lsc and ls.find_child("scroll_up", true, false) and ls.find_child("scroll_down", true, false) \
						and lsc.get_children(true).any(func(c): return c is TouchScroll):
					lessons_ok += 1
	check(lessons == 30 and lessons_ok == lessons, "all %d lessons have swipe scrolling and ▲ / ▼ (%d ok)" % [lessons, lessons_ok])
	var lsc2: ScrollContainer = get_tree().current_scene.find_child("PageScroll", true, false)
	var lmid := lsc2.get_global_rect().get_center()
	await _swipe_touch(lmid, lmid - Vector2(0, 260))
	check(lsc2.scroll_vertical >= 200, "finger swipe scrolls a lesson")
	var lat := lsc2.scroll_vertical
	await _click(get_tree().current_scene.find_child("scroll_up", true, false))
	await get_tree().create_timer(0.5).timeout
	check(lsc2.scroll_vertical < lat, "the ▲ button scrolls a lesson up")
	await _click(get_tree().current_scene.find_child("scroll_down", true, false))
	await get_tree().create_timer(0.5).timeout
	check(lsc2.scroll_vertical > 0, "the ▼ button scrolls a lesson down")


func _tutorial_button(name: String) -> Control:
	var layer := get_tree().current_scene.get_node_or_null("Tutorial")
	return layer.find_child(name, true, false) if layer else null


func _test_tutorial() -> void:
	Game.user = {}
	check(not Tutorial.is_active(), "guest tutorial only before anyone has played")
	var uid := DB.register_user("rookie", "").user.id as int
	Game.user = DB.get_user(uid)
	check(not Tutorial.is_active(), "no tutorial until it is started")
	Tutorial.start_for_player()
	Game.history.clear()
	Game.goto("map")
	await _frames(4)
	check(Tutorial.current_step() == "map_island", "map step shown")
	var hand: Control = get_tree().current_scene.find_child("Hand", true, false)
	var luzon: TextureButton = get_tree().current_scene.find_child("luzon", true, false)
	var island: Rect2 = get_tree().current_scene.island_rect(luzon)
	check(hand != null and hand.visible and island.grow(40).has_point(hand.position + hand.pivot_offset),
		"the hand points at Luzon")
	luzon.pressed.emit()
	await _frames(4)
	check(_scene_is("island") and Tutorial.current_step() == "island_languages", "island step")
	for b in get_tree().current_scene.find_children("*", "TextureButton", true, false):
		if b.texture_normal == UI.tex.btn_region_luzon:
			b.pressed.emit()
	await _frames(4)
	check(_scene_is("language") and Tutorial.current_step() == "language_pick", "language step")
	Tutorial._steps_screen.find_child("Tutorial", true, false)
	var pick = Tutorial._target
	pick.pressed.emit()
	await _frames(4)
	check(_scene_is("difficulty") and Tutorial.current_step() == "level_easy", "level step")
	get_tree().current_scene.easy_start.pressed.emit()
	await _frames(4)
	check(_scene_is("lesson") and Tutorial.current_step() == "lesson_study", "lesson study step")
	await _click(_tutorial_button("got_it"))
	await _frames(3)
	check(Tutorial.current_step() == "lesson_start", "then START QUIZ is pointed at")
	(Tutorial._target as BaseButton).pressed.emit()
	await _frames(4)
	check(_scene_is("quiz") and Tutorial.current_step() == "quiz_answer", "quiz steps")
	for step in ["quiz_spirit", "quiz_warrior", ""]:
		await _click(_tutorial_button("got_it"))
		await _frames(3)
		check(Tutorial.current_step() == step, "quiz step %s" % step)
	Game.last_result = {"passed": true, "score": 100, "correct": 10, "total": 10, "hearts": 5,
		"summary": DB.record_quiz(uid, Game.language_code, 1, "", 100, 10, 10, 5, true)}
	Game.goto("results")
	await _frames(4)
	check(Tutorial.current_step() == "results_rewards", "results step")
	await _click(_tutorial_button("got_it"))
	await _frames(3)
	check(Tutorial.current_step() == "results_home", "then HOME is pointed at")
	await _click(get_tree().current_scene.find_child("nav_home", true, false))
	await _frames(5)
	check(_scene_is("map") and Tutorial.current_step() == "map_pearls", "back on the map, the tour shows the pearls")
	for step in ["map_spirit", "map_more", "nav_gallery", "nav_profile", "map_settings", "map_guide"]:
		await _click(_tutorial_button("got_it"))
		await _frames(3)
		check(Tutorial.current_step() == step, "map tour step %s" % step)
		check(Tutorial._target_rect().size != Vector2.ZERO, "map tour step %s points at something" % step)
	check(Tutorial.is_active(), "tutorial still running until the last step")
	await _click(_tutorial_button("got_it"))
	await _frames(3)
	check(not Tutorial.is_active(), "tutorial finished")
	Game.goto("map")
	await _frames(4)
	check(Tutorial.current_step() == "", "finished tutorial stays away")
	# The Guide (GABAY) can replay the tour; SKIP ends it.
	await _click(get_tree().current_scene.find_child("guide_button", true, false))
	await _frames(3)
	check(_scene_is("guide"), "GABAY opens the guide")
	await _click(get_tree().current_scene.find_child("replay_tour", true, false))
	await _frames(5)
	check(Tutorial.is_active() and Tutorial.current_step() == "map_island", "tutorial can be replayed")
	await _click(_tutorial_button("skip"))
	await _frames(3)
	check(not Tutorial.is_active() and get_tree().current_scene.get_node_or_null("Tutorial") == null, "skip ends it")


func _test_guide_pages() -> void:
	GuidePages.enabled = true
	var uid := DB.register_user("firsttimer", "").user.id as int
	Game.user = DB.get_user(uid)
	Game.history.clear()
	Game.goto("map")
	await _frames(3)
	var popup := get_tree().current_scene.find_child("TutorialPopup", true, false)
	check(popup != null, "first visit to the map shows the welcome walkthrough")
	var next: Button = popup.find_child("next", true, false)
	for i in GuidePages.WELCOME.size():
		await _click(next)
		await _frames(1)
	await _frames(2)
	check(not is_instance_valid(popup), "the walkthrough closes after the last page")
	Game.goto("map")
	await _frames(3)
	check(get_tree().current_scene.find_child("TutorialPopup", true, false) == null, "tips show only once")
	# Screens covered by the hand tour have no separate tip; these two do.
	for key in ["gallery", "spirit"]:
		Game.region_code = "luzon"
		Game.language_code = "tl"
		Game.goto({"language": "language", "difficulty": "difficulty", "gallery": "gallery", "spirit": "spirit"}[key])
		await _frames(3)
		check(get_tree().current_scene.find_child("TutorialPopup", true, false) != null, "%s tip on first visit" % key)
		check(DB.has_seen_tutorial(uid, key), "%s tip remembered" % key)
	# The Guide lists every topic and can show the tips again.
	Game.goto("guide")
	await _frames(3)
	for topic in GuidePages.GUIDE_TOPICS:
		check(get_tree().current_scene.find_child("topic_" + topic[1], true, false) != null, "guide topic %s" % topic[1])
	await _click(get_tree().current_scene.find_child("topic_quiz", true, false))
	await _frames(2)
	check(get_tree().current_scene.find_child("TutorialPopup", true, false) != null, "guide topic opens its pages")
	Game.handle_back()
	await _frames(2)
	check(get_tree().current_scene.find_child("TutorialPopup", true, false) == null, "the back key closes the pages")
	await _click(get_tree().current_scene.find_child("reset_tips", true, false))
	check(not DB.has_seen_tutorial(uid, "quiz") and DB.has_seen_tutorial(uid, "welcome"), "tips reset (welcome kept)")
	# More screens explain themselves on the first visit.
	for key in ["leaderboard", "stories", "profile", "settings"]:
		Game.goto(key)
		await _frames(3)
		check(get_tree().current_scene.find_child("TutorialPopup", true, false) != null, "%s tip on first visit" % key)
		Game.handle_back()
		await _frames(2)
	for topic in GuidePages.GUIDE_TOPICS:
		check(not GuidePages.pages_for(topic[1]).is_empty(), "guide topic %s has pages" % topic[1])
	# Getting Started checklist.
	var steps := DB.getting_started(uid)
	check(steps.size() == 12 and steps[0][1] and not steps[2][1], "checklist starts with only the Guardian created")
	check(steps[5][1] and steps[4][1], "visiting the Gallery and the Guiding Spirit is checked")
	DB.mark_lesson_done(uid, "tl", 1)
	DB.record_quiz(uid, "tl", 1, "", 100, 10, 10, 5, true)
	steps = DB.getting_started(uid)
	check(steps[1][1] and steps[2][1] and steps[3][1], "lesson, Easy quiz and culture checked off")
	Game.goto("guide")
	await _frames(3)
	var list := get_tree().current_scene.find_child("checklist", true, false)
	var list_text := str(list.find_children("*", "Label", true, false).map(func(l): return l.text)) if list else ""
	check(list != null and ("do this next" in list_text or "gawin ito susunod" in list_text),
		"the Guide shows the checklist and what to do next")
	DB.reset_tutorials(uid)
	check(DB.getting_started(uid)[4][1], "showing tips again keeps the checklist")
	DB.mark_tutorial_seen(uid, "welcome")
	# A brand-new player's screen tips wait for the welcome walkthrough.
	var other := DB.register_user("newcomer", "").user.id as int
	Game.user = DB.get_user(other)
	Game.goto("gallery")
	await _frames(3)
	check(get_tree().current_scene.find_child("TutorialPopup", true, false) == null, "screen tips wait for the welcome")
	check(DB.delete_user(other) and not DB.has_seen_tutorial(other, "welcome"), "deleting a player clears tutorial state")
	GuidePages.enabled = false


func _test_pearls() -> void:
	var uid := DB.register_user("pearlhunter", "").user.id as int
	Game.user = DB.get_user(uid)
	# Every playable language of an island lights its pearl; all three light the Pearl of the Orient.
	var lit: Array = []
	var s := {}
	for code in ["tl", "ilo", "pam", "bcl", "ceb", "hil", "war", "bis", "tsg", "cbk"]:
		for d in [1, 2, 3]:
			s = DB.record_quiz(uid, code, d, "", 100, 9, 10, 4, true)
			lit.append_array(s.new_badges)
		if code == "pam":
			check(lit.is_empty() and DB.get_pearl_progress(uid, "luzon") == {"mastered": 3, "total": 4},
				"three of four Luzon languages: still dark (3/4)")
		if code == "bcl":
			check(lit == ["core_luzon"] and DB.get_restored_cores(uid) == ["luzon"], "all four Luzon languages light the Luzon Pearl")
		if code == "war":
			check(lit == ["core_luzon", "core_visayas"], "all three Visayas languages light the Visayas Pearl")
	check(lit == ["core_luzon", "core_visayas", "core_mindanao", "pearl"], "Mindanao, then the Pearl of the Orient")
	# The map shows the lit pearls and progress.
	Game.goto("map")
	await _frames(3)
	var map := get_tree().current_scene
	check(map.find_child("pearl_luzon", true, false).lit and map.find_child("pearl_orient", true, false).lit, "map pearls lit")
	check(map.find_child("progress_luzon", true, false).text == "4/4", "map shows 4/4")
	# Results play the animation for each new pearl, one after the other.
	Game.language_code = "cbk"
	Game.difficulty = 3
	Game.category_code = ""
	Game.last_result = {"passed": true, "score": 100, "correct": 9, "total": 10, "hearts": 4, "summary": s}
	Game.goto("results")
	await _frames(3)
	var c: Control = get_tree().current_scene.find_child("PearlCelebration", true, false)
	check(c != null and c.badge == "core_mindanao", "Mindanao Pearl animation plays")
	await get_tree().create_timer(2.2).timeout
	var pearl: PearlOrb = c.pearl
	check(pearl.light == 1.0, "the pearl has lit up")
	check(c.find_child("Sparkles", true, false) != null, "sparkles burst")
	await _click(c.find_child("continue", true, false))
	await _frames(3)
	c = get_tree().current_scene.find_child("PearlCelebration", true, false)
	check(c != null and c.badge == "pearl", "then the Pearl of the Orient animation")
	Game.handle_back()
	await _frames(3)
	check(get_tree().current_scene.find_child("PearlCelebration", true, false) == null and _scene_is("results"),
		"the back key closes the animation, staying on results")


func _test_spirits() -> void:
	# Three personalities, each with every kind of line. The spirits have no voice.
	var names := {"luzon": "Maelor", "visayas": "Marea", "mindanao": "Lanora"}
	for region in names:
		check(Spirit.spirit_name(region) == names[region], "%s spirit is %s" % [region, names[region]])
		check(not Spirit.persona(region).has("voice"), "%s spirit has no voice settings" % region)
		for kind in ["greet", "correct", "wrong", "hint", "pass", "fail", "pronounce", "unknown", "about"]:
			for lang in ["fil", "en"]:
				UI.lang = lang
				check(Spirit.line(region, kind) != "", "%s %s line (%s)" % [region, kind, lang])
	UI.lang = "fil"
	check(not Spirit.has_method("say") and not ResourceLoader.exists("res://assets/voice/manifest.json"),
		"no spirit voice clips or playback")
	# The brain answers real questions.
	UI.lang = "en"
	var a: Dictionary = await SpiritBrain.ask("How do I say thank you?", "tl")
	check(a.intent == "translate" and "Salamat" in a.text and a.say[0] == ["tl", "Salamat"], "how do I say thank you")
	a = await SpiritBrain.ask("how do you say water in Cebuano", "tl")
	check("Tubig" in a.text and a.say[0][0] == "ceb", "a language named in the question")
	a = await SpiritBrain.ask("What does kumusta mean?", "ceb")
	check(a.intent == "translate" and "How are you" in a.text, "what does kumusta mean")
	a = await SpiritBrain.ask("ano ang ibig sabihin ng tubig", "tl")
	check("Water" in a.text, "asked in Filipino")
	a = await SpiritBrain.ask("Pronounce salamat", "tl")
	check(a.intent == "pronounce" and "sa·LA·mat" in a.text, "pronounce")
	a = await SpiritBrain.ask("Is this correct: gusto ko tubig", "tl")
	check(a.intent == "check" and "Missing word" in a.text, "grammar check through the spirit")
	a = await SpiritBrain.ask("Tell me about Sinulog", "ceb")
	check(a.intent == "culture" and "Santo Ni" in a.text, "culture question")
	a = await SpiritBrain.ask("What should I do next?", "tl")
	check(a.intent == "advice", "advice")
	a = await SpiritBrain.ask("Who are you?", "mdh")
	check("Lanora" in a.text, "each spirit introduces itself")
	a = await SpiritBrain.ask("the cat sleeps on the moon", "tl")
	check(a.intent == "unknown", "unknown questions get a friendly answer")
	UI.lang = "fil"
	# The chat screen.
	Game.user = DB.login_user("juan", "secret1").user
	Game.language_code = "hil"
	Game.goto("spirit")
	await _frames(3)
	var screen := get_tree().current_scene
	check(screen.find_child("chat_log", true, false).get_child_count() == 1, "the spirit greets you")
	var reply: Dictionary = await screen.ask("salamat")
	await _frames(2)
	check(reply.intent == "translate" and screen.find_child("chat_log", true, false).get_child_count() == 3, "chat shows question and answer")
	# The spirit reacts during the quiz.
	Game.language_code = "tl"
	Game.difficulty = 1
	Game.category_code = ""
	Game.goto("quiz")
	await _frames(3)
	var quiz := get_tree().current_scene
	quiz._answer(quiz.questions[0].answer)
	check("Maelor:" in quiz.feedback_label.text and quiz.spirit_said != "", "Maelor reacts to a right answer")
	Game.leave_warning = Callable()  # the test leaves the quiz half-way


func _test_play_quiz_through_ui() -> void:
	var uid := DB.register_user("tester", "secret3").user.id as int
	Game.user = DB.get_user(uid)
	Game.language_code = "war"
	Game.category_code = ""
	for d in [1, 2, 3]:
		Game.difficulty = d
		Game.goto("quiz")
		await _frames()
		var quiz := get_tree().current_scene
		var total: int = quiz.questions.size()
		for i in total:
			var q: Dictionary = quiz.questions[quiz.index]
			if i == 0:
				quiz._use_hint()
			if i == 1:
				quiz._answer("definitely wrong")
			else:
				quiz._answer(q.answer)
			quiz._next()
			await _frames(1)
		await _frames()
		check(get_tree().current_scene.scene_file_path == Game.SCENES.results, "difficulty %d ends on results" % d)
		check(Game.last_result.passed and Game.last_result.hearts == 4, "difficulty %d passed with 4 hearts" % d)
		check(Game.last_result.correct == total - 1, "difficulty %d correct count" % d)
	check(DB.get_mastered_language_count(uid, "visayas") == 1, "waray mastered through the UI")
	check(not "core_visayas" in DB.get_badges(uid) and DB.get_pearl_progress(uid, "visayas").mastered == 1,
		"one Visayas language is 1/3 of the Visayas Pearl")
	# Losing all hearts fails the quiz.
	Game.difficulty = 1
	Game.goto("quiz")
	await _frames()
	var quiz := get_tree().current_scene
	for i in Game.MAX_HEARTS:
		quiz._answer("wrong")
		quiz._next()
		await _frames(1)
	await _frames()
	check(not Game.last_result.passed, "quiz failed after losing all hearts")


## ISO/IEC 25010 qualities built into the game.
func _test_quality() -> void:
	var uid := DB.register_user("quality", "").user.id as int
	Game.user = DB.get_user(uid)
	# Performance efficiency: every screen opens quickly.
	Game.region_code = "luzon"
	Game.language_code = "tl"
	Game.difficulty = 1
	Game.category_code = ""
	var slowest := 0
	var slow_name := ""
	for screen in ["map", "island", "language", "difficulty", "lesson", "gallery", "spirit", "profile", "leaderboard", "guide"]:
		var t0 := Time.get_ticks_msec()
		Game.goto(screen)
		await _frames(2)
		var ms := Time.get_ticks_msec() - t0
		if ms > slowest:
			slowest = ms
			slow_name = screen
	check(slowest < 2000, "every screen opens in under 2 s (slowest: %s %d ms)" % [slow_name, slowest])

	# Reliability: the data check passes, and a bad row is found.
	var r: Dictionary = DB.verify_data()
	check(r.ok and r.checked.size() >= 7, "game data check passes (%s)" % str(r.problems))
	DB._exec("UPDATE rewards SET amount = -5 WHERE user_id = ?;", [uid])
	DB.add_reward(uid, "word_fragment", 1)
	DB._exec("UPDATE rewards SET amount = -5 WHERE user_id = ?;", [uid])
	check(not DB.verify_data().ok, "the data check finds a negative reward")
	DB._exec("UPDATE rewards SET amount = 0 WHERE user_id = ?;", [uid])

	# Safety: backups before deleting a player, and restoring them.
	var before := DB.list_backups().size()
	var gone := DB.register_user("oops", "").user.id as int
	DB.add_reward(gone, "word_fragment", 7)
	check(DB.delete_user(gone), "player deleted")
	var backups := DB.list_backups()
	check(backups.size() > 0 and "before-delete" in backups[0] and backups.size() <= DB.BACKUPS_KEPT, "a backup is made before deleting a player")
	check(DB.restore_backup(backups[0]), "backup restored")
	var back: Dictionary = DB.login_user("oops", "")
	check(back.ok and DB.get_rewards(back.user.id).word_fragment == 7, "the deleted player is back with their rewards")
	check(DB.list_backups().any(func(b): return "before-restore" in b), "the restore itself can be undone")
	DB.delete_user(back.user.id)
	Game.user = DB.get_user(uid)

	# Reliability: a damaged database is replaced by the newest backup.
	var path := "user://quality_check.db"
	DB.open(path)
	DB.register_user("saved", "")
	DB.backup_now()
	DB.close()
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("this is not a database".repeat(200))
	f.close()
	check(DB.open(path) and DB.recovered, "damaged save detected and restored from the backup")
	check(DB.login_user("saved", "").ok, "the restored data has the player")
	for b in DB.list_backups():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(b))
	DB.close()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DB.open(TEST_DB)
	DB.recovered = false
	Game.user = DB.get_user(uid)

	# Safety: leaving a quiz half-way asks first; STAY keeps the quiz.
	Game.goto("quiz")
	await _frames(3)
	var quiz := get_tree().current_scene
	Game.goto("map")
	await _frames(2)
	check(_scene_is("map"), "nothing to lose before answering: the quiz is left freely")
	Game.goto("quiz")
	await _frames(3)
	quiz = get_tree().current_scene
	quiz._answer(quiz.questions[0].answer)
	Game.handle_back()
	await _frames(2)
	var warn := quiz.find_child("LeaveWarning", true, false)
	check(_scene_is("quiz") and warn != null, "leaving a quiz half-way asks first")
	warn.canceled.emit()
	await _frames(2)
	check(_scene_is("quiz"), "STAY keeps the quiz")
	Game.goto("map")
	await _frames(2)
	quiz.find_child("LeaveWarning", true, false).confirmed.emit()
	await _frames(3)
	check(_scene_is("map"), "LEAVE leaves the quiz")
	check(not Game.leave_warning.is_valid(), "the warning is cleared after leaving")

	# Safety: break reminder after 30 minutes of play.
	Game._break_timer = Game.BREAK_EVERY - 0.01
	await _frames(3)
	check(get_tree().current_scene.find_children("*", "AcceptDialog", true, false).size() > 0, "break reminder shown")
	DB.set_setting("break_reminder", "0")
	Game.goto("map")
	await _frames(2)
	Game._break_timer = Game.BREAK_EVERY - 0.01
	await _frames(3)
	check(get_tree().current_scene.find_children("*", "AcceptDialog", true, false).is_empty(), "break reminder can be turned off")
	DB.set_setting("break_reminder", "1")

	# Compatibility: the game goes quiet in the background and comes back.
	Sound.set_background(true)
	check(Sound.in_background, "sound pauses in the background")
	Sound.set_background(false)
	check(not Sound.in_background, "sound resumes")

	# Security: deleted data is overwritten, passwords are hashed.
	check(str(DB._select("PRAGMA secure_delete;")[0].values()[0]) == "1", "secure delete is on")
	var pw: Dictionary = DB.register_user("secretive", "hunter22").user
	var row := DB._select_one("SELECT password_hash FROM users WHERE id = ?;", [pw.id])
	check(not "hunter22" in str(row) and str(row.password_hash).length() == 64, "password stored only as a hash")
	DB.delete_user(pw.id)
	for b in DB.list_backups():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(b))


func _tap_at(p: Vector2) -> void:
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = p
		e.global_position = p
		get_viewport().push_input(e, true)
		await _frames(1)


## Taps land where the finger is: on a language map's labels, and on the
## sea right next to a small island of the Main Island map.
func _test_easy_touch() -> void:
	var uid := DB.register_user("toucher", "").user.id as int
	Game.user = DB.get_user(uid)
	DB.mark_tutorial_seen(uid, "welcome")
	Game.region_code = "luzon"
	Game.goto("language")
	await _frames(3)
	var map_img: TextureRect = null
	for t in get_tree().current_scene.find_children("*", "TextureRect", true, false):
		if t.texture == UI.tex["lang_map_luzon"]:
			map_img = t
	var tap: Button = map_img.get_child(0)
	check(tap.get_global_rect().is_equal_approx(map_img.get_global_rect()), "the whole language map is tappable")
	var sc: ScrollContainer = map_img.get_parent().get_parent()
	sc.ensure_control_visible(map_img)
	await _frames(2)
	var r := map_img.get_global_rect()
	for f in [Vector2(0.2, 0.3), Vector2(0.5, 0.5), Vector2(0.8, 0.7)]:
		Game.overlays.clear()
		await _tap_at(r.position + r.size * f)
		check(not Game.overlays.is_empty(), "tapping the language map at %s enlarges it" % f)
		for o in Game.overlays:
			o.queue_free()
		await _frames(2)
	for region in ["luzon", "visayas", "mindanao"]:
		Game.overlays.clear()
		Game.goto("map")
		await _frames(4)
		var b: TextureButton = get_tree().current_scene.find_child(region, true, false)
		var art := b.texture_normal.get_image()
		var mask := b.texture_click_mask
		check(mask.get_true_bit_count() > 1.5 * art.get_used_rect().size.x, "%s has a tap area" % region)
		# A sea pixel next to the land that is inside the tap area.
		var spot := Vector2i(-1, -1)
		for y in range(0, art.get_height(), 3):
			for x in range(0, art.get_width(), 3):
				if mask.get_bitv(Vector2i(x, y)) and art.get_pixel(x, y).a < 0.05:
					spot = Vector2i(x, y)
					break
			if spot.x >= 0:
				break
		var br := b.get_global_rect()
		var s := minf(br.size.x / art.get_width(), br.size.y / art.get_height())
		var origin := br.position + (br.size - Vector2(art.get_size()) * s) / 2
		await _tap_at(origin + (Vector2(spot) + Vector2(0.5, 0.5)) * s)
		await _frames(3)
		check(spot.x >= 0 and _scene_is("island") and Game.region_code == region, "tapping the sea next to %s opens it" % region)


## Another program holding the database (e.g. DB Browser for SQLite with
## unsaved changes): the result is not half-saved, the player is told, and
## TRY AGAIN saves it once the file is free.
func _test_save_when_locked() -> void:
	var uid := DB.register_user("locked", "").user.id as int
	Game.user = DB.get_user(uid)
	Game.language_code = "tl"
	Game.region_code = "luzon"
	Game.difficulty = 1
	Game.category_code = ""
	var other := SQLite.new()
	other.path = DB.db_path
	other.verbosity_level = SQLite.QUIET
	check(other.open_db() and other.query("BEGIN IMMEDIATE;"), "another program locks the database")
	var args := [uid, "tl", 1, "", 100, 10, 10, 5, true]
	var s: Dictionary = DB.record_quiz.callv(args)
	check(not s.saved and "locked" in s.error, "a locked database is reported, not ignored")
	check(DB.get_progress(uid, "tl")[1].completed == false and DB.get_rewards(uid).word_fragment == 0
		and DB._select_one("SELECT COUNT(*) AS n FROM quiz_attempts WHERE user_id = ?;", [uid]).n == 0,
		"nothing is half-saved")
	Game.last_result = {"passed": true, "score": 100, "correct": 10, "total": 10, "hearts": 5, "summary": s, "save_args": args}
	Game.goto("results")
	await _frames(3)
	var panel := get_tree().current_scene.find_child("not_saved", true, false)
	check(panel != null, "the Results screen says the progress was not saved")
	var texts := get_tree().current_scene.find_children("*", "Label", true, false).map(func(l): return l.text)
	check(not texts.any(func(t): return "unlocked" in t), "nothing is shown as unlocked when it was not saved")
	other.query("ROLLBACK;")
	other.close_db()
	panel.find_child("try_again", true, false).pressed.emit()
	await _frames(4)
	check(DB.get_progress(uid, "tl")[1].completed and DB.get_rewards(uid).word_fragment == 10, "TRY AGAIN saves it")
	check(_scene_is("results") and get_tree().current_scene.find_child("not_saved", true, false) == null, "and the warning goes away")
	check(DB.record_quiz(uid, "tl", 1, "", 100, 10, 10, 5, true).saved, "normal saves report saved")


## Play time follows the real clock (not frame times), stops while the game
## is in the background, and the Profile shows it ticking as h:mm:ss.
func _test_playtime() -> void:
	var uid := DB.register_user("clockwatcher", "").user.id as int
	Game.login(DB.get_user(uid))
	DB.mark_tutorial_seen(uid, "welcome")
	DB.mark_tutorial_seen(uid, "profile")
	await _frames(2)
	Game._unsaved_playtime = 0.0
	var t0 := Time.get_ticks_msec()
	OS.delay_msec(1500)  # one long, slow frame
	await _frames(2)
	var counted := Game._unsaved_playtime
	var real := (Time.get_ticks_msec() - t0) / 1000.0
	check(absf(counted - real) < 0.3, "a slow frame counts in full (%.2f s of %.2f s)" % [counted, real])
	Game._notification(NOTIFICATION_APPLICATION_PAUSED)
	var paused_at := Game._unsaved_playtime
	OS.delay_msec(800)
	await _frames(3)
	check(Game._unsaved_playtime == paused_at, "no play time while the game is in the background")
	Game._notification(NOTIFICATION_APPLICATION_RESUMED)
	await _frames(3)
	check(Game._unsaved_playtime - paused_at < 0.3, "the background time is not added when the game comes back")
	Game._last_tick_usec = Time.get_ticks_usec() - 3600 * 1000000
	await _frames(1)
	check(Game._unsaved_playtime < 20.0, "a long sleep of the device is not counted")
	check(Game.format_playtime(3725) == "1:02:05", "play time shown as h:mm:ss")
	DB.add_playtime(uid, 3600)
	Game.goto("profile")
	await _frames(3)
	var shown := Game.playtime_seconds()
	var label: Label = get_tree().current_scene.find_child("playtime", true, false)
	check(label != null and label.text.begins_with("Playtime: 1:00:") and Game.format_playtime(shown - 1) <= label.text.get_slice(" ", 1)
		and label.text.get_slice(" ", 1) <= Game.format_playtime(shown + 1), "the Profile shows the play time with seconds (%s)" % label.text)
	var before := label.text
	await get_tree().create_timer(2.2).timeout
	check(label.text != before and label.text.begins_with("Playtime: 1:00:"), "and it keeps ticking while the Profile is open (%s -> %s)" % [before, label.text])


## Moving to another island keeps the first island's progress, and the
## Profile shows every island, not only the current one.
func _test_progress_across_islands() -> void:
	var uid := DB.register_user("islandhopper", "").user.id as int
	Game.login(DB.get_user(uid))
	DB.mark_tutorial_seen(uid, "welcome")
	DB.mark_tutorial_seen(uid, "profile")
	for d in [1, 2, 3]:
		DB.record_quiz(uid, "tl", d, "", 120, 10, 10, 5, true)
	DB.record_quiz(uid, "ceb", 1, "", 115, 9, 10, 3, true)
	Game.logout()
	Game.login(DB.login_user("islandhopper", "").user)
	await _frames(2)
	var tl := DB.get_progress(uid, "tl")
	check(tl[1].completed and tl[2].completed and tl[3].completed, "Tagalog progress is kept after playing in the Visayas")
	UI.lang = "en"
	Game.goto("profile")
	await _frames(3)
	var texts := get_tree().current_scene.find_children("*", "Label", true, false).map(func(l): return l.text)
	check(texts.has("Current island: Visayas"), "the Profile names the current island")
	check(texts.any(func(t): return t.begins_with("Luzon: 3 levels passed")), "Luzon's progress is still shown")
	check(texts.any(func(t): return t.begins_with("Visayas: 1 level passed")), "Visayas progress is shown")
	var row := get_tree().current_scene.find_child("progress_tl", true, false)
	check(row != null and row.find_children("*", "Label", true, false).any(func(l): return "MASTERED" in l.text),
		"Tagalog is shown as mastered")
	check(get_tree().current_scene.find_child("progress_ceb", true, false) != null, "Cebuano is listed too")
	UI.lang = "fil"


## The tutorial and the guide speak the game's language, and name the
## buttons as they read on screen.
func _test_tutorial_language() -> void:
	for topic in GuidePages.GUIDE_TOPICS:
		check(topic.size() == 3 and topic[2] != "", "guide topic %s has a Filipino name" % topic[1])
		for page in GuidePages.pages_for(topic[1]):
			check(page.get("title_fil", "") != "" and page.get("text_fil", "") != "" and page.text_fil != page.text,
				"guide page '%s' has Filipino text" % page.title)
	for st in DB.getting_started(Game.user_id()):
		check(st.size() == 3 and st[2] != st[0], "checklist step '%s' has Filipino text" % st[0])
	# The first tutorial bubble, in each language.
	var saved_user := Game.user
	for lang in ["fil", "en"]:
		UI.lang = lang
		Game.user = {}
		Tutorial._save({}, Tutorial.GUEST)
		var users := DB.get_users()
		for u in users:
			pass
		Game.goto("title")
		await _frames(4)
		var bubble = get_tree().current_scene.find_child("Bubble", true, false)
		if users.is_empty() and bubble != null:
			var text: String = " ".join(bubble.find_children("*", "Label", true, false).map(func(l): return l.text))
			var button: String = UI.t("start")
			check(button in text, "the %s tutorial names the %s button" % [lang, button])
			check(("Pindutin" in text) == (lang == "fil"), "the tutorial is in %s" % lang)
	Tutorial._save({"finished": true}, Tutorial.GUEST)
	Tutorial._clear()
	Game.user = saved_user
	# Guide screen and pop-up buttons in Filipino.
	UI.lang = "fil"
	var uid := DB.register_user("tagalista", "").user.id as int
	Game.user = DB.get_user(uid)
	DB.mark_tutorial_seen(uid, "welcome")
	GuidePages.enabled = true
	Game.goto("guide")
	await _frames(3)
	var texts := get_tree().current_scene.find_children("*", "Label", true, false).map(func(l): return l.text)
	check(texts.has("Pagsisimula") and texts.has("Ang Pangunahing Isla"), "the GABAY screen is in Filipino")
	await _click(get_tree().current_scene.find_child("topic_quiz", true, false))
	await _frames(2)
	var popup := get_tree().current_scene.find_child("TutorialPopup", true, false)
	var ptexts := popup.find_children("*", "Label", true, false).map(func(l): return l.text)
	check(ptexts.has("Oras na ng pagsusulit!") and ptexts.any(func(t): return "I-TSEK" in t), "the quiz page is in Filipino and names I-TSEK")
	check(popup.find_child("next", true, false).text == "TARA NA!", "the pop-up buttons are in Filipino")
	Game.handle_back()
	await _frames(2)
	GuidePages.enabled = false
