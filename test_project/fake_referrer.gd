extends Object
## A stand-in for the ManalensInstallReferrer Android plugin singleton (main.gd,
## mode `install_referrer`). getInstallReferrer() answers on the next frame,
## as the plugin answers after Play does, with the next of `answers`; with
## none left it never answers (Play gave no answer).

signal install_referrer(code: int, referrer: String, click_s: String, install_begin_s: String)

var calls := 0
var answers: Array = []  # [code, referrer, click_s, install_begin_s]


func getInstallReferrer() -> void:
	calls += 1
	if answers.is_empty():
		return
	var answer: Array = answers.pop_front()
	install_referrer.emit.call_deferred(answer[0], answer[1], answer[2], answer[3])
