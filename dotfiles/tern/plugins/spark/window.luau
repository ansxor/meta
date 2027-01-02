--!strict
-- Window half for Spark: registers a palette command to open a Spark Deck block.

tern.command({
	id = "open",
	title = "Open Spark Deck",
	description = "Start a 4-way Tinder brainstorming session with an ACP agent",
	icon = "spark",
	run = function(cx)
		cx:new_block("spark.deck", {}, "beside")
	end,
})
