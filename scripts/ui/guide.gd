class_name Guide
extends RefCounted
## What each screen is for, in a few lines: shown the first time it's opened and again from
## the top bar's Help button.

const PAGES := {
	"home": ["Welcome, manager", [
		"You run a T20 franchise: pick the team, plan the match, and build a squad that wins the league.",
		"The button at the top right always takes you to the next thing: pick your team, play the match, then on to the next one.",
		"Your game saves itself after every match. Menu takes you back to the start screen, where you can keep several careers.",
		"Every screen explains itself the first time you open it. Help at the top brings that back."]],
	"squad": ["Squad", [
		"Click a player for their attributes, habits, morale and season.",
		"Attributes run from 1 to 20. Green is good, red is poor.",
		"Morale matters: unhappy players start matches short of confidence and cost more to keep. Have a word with them here, but only once every few days."]],
	"tactics": ["Tactics", [
		"Drag players to change the batting order, or drag a reserve onto someone to swap them.",
		"You can field only four overseas players, marked (OS).",
		"You need a keeper and at least five bowlers. The selection check tells you what's missing.",
		"The Opposition Report shows who to worry about, where they score and what troubles them."]],
	"match": ["Match Day", [
		"Give a team talk first: what works depends on whether you're favourites and on who's listening.",
		"Press Continue to play and pause, or go ball by ball and over by over at the bottom.",
		"Instructions on the right change as you bat or bowl: your approach, who bowls next, what to bowl to each batter, and the field. Click a fielder to move them.",
		"At the innings break you can bring on one impact player from the bench for the second half.",
		"Messages to the middle last two overs, then you have to wait."]],
	"training": ["Training", [
		"Two sessions a day between matches. Pick a template, or set any day by hand.",
		"Hard sessions teach more but leave players tired and likelier to get hurt.",
		"Young players gain the most, until they reach their potential. Give anyone their own focus on the right."]],
	"staff": ["Staff", [
		"Coaches make training teach more, the physio cuts injuries, the chief scout speeds up scouting, and a good assistant suggests team talks.",
		"Hiring pays off whoever has the job now. The market changes between seasons."]],
	"scouting": ["Scouting", [
		"Other clubs' players show as ranges, like 12-16, until you know them better.",
		"Send a scout to a player or a whole club. Know someone well and you learn where they score and what troubles them."]],
	"transfers": ["Transfers", [
		"Until halfway through the season you can bid for players at other clubs and sign free agents.",
		"Agree a fee with the club, then a wage with the player. You need the money, room in the wage budget, and an overseas place if they need one.",
		"Renew contracts under Our Contracts before they run out."]],
	"auction": ["Auction", [
		"Between seasons, first decide who to release and who to keep. Then players come up one at a time.",
		"The winning bid is the player's salary for the year, out of your purse. Other clubs bid for what they need.",
		"Bid step by step, or set a maximum and let it bid for you. Scout reports show a player's exact ratings, but you only have a few."]],
	"finances": ["Finances", [
		"Money comes from home gates, prize money and the league's central income; wages go out all year.",
		"The wage budget is your auction purse. Beat the board's expectations and it grows."]],
}


static func has_page(screen: String) -> bool:
	return PAGES.has(screen)


static func text(screen: String) -> String:
	return "\n\n".join(PAGES[screen][1])
