"""Announcement-style sentence corpus for the Vivo Announcer "Natural Voice (On Core)" engine.

The voice library is built by having Kokoro read these sentences; the Core then re-uses stretches of them.
The closer a real announcement is to sentences in here, the longer the natural stretches the Core can play,
so the corpus is built from announcement templates with many fillers (times, places, events, names, numbers),
written in words (no digits) so every word lines up with Kokoro's word timings.

    from corpus import build_corpus
    sentences = build_corpus(n=6000, seed=1, extra_path=None)

Version 0.1.0.0  Vivo Technologies
"""
import random
import re

__version__ = "0.1.0.0"

ONES = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
MINUTES = ["o'clock", "oh five", "ten", "fifteen", "twenty", "twenty five", "thirty", "thirty five", "forty",
           "forty five", "fifty", "fifty five"]
DAYPART = ["a m", "p m", "this morning", "this afternoon", "this evening", "tonight", "today", "tomorrow"]
DAYS = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
DURATIONS = ["five minutes", "ten minutes", "fifteen minutes", "twenty minutes", "thirty minutes", "forty five minutes",
             "one hour", "two hours", "a few minutes", "about five minutes", "about ten minutes", "one minute"]
COUNT = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
         "thirteen", "fourteen", "fifteen", "twenty", "twenty one", "thirty", "forty", "fifty", "one hundred",
         "two hundred", "three hundred", "one hundred and twelve", "two hundred and five"]
ORDINAL = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth"]
LETTERS = ["a", "b", "c", "d", "e"]

PLACES = [
    "the lobby", "the main lobby", "the front desk", "the reception desk", "the cafeteria", "the gym", "the pool",
    "the locker rooms", "the library", "the auditorium", "the main hall", "the board room", "the training room",
    "the parking garage", "the parking lot", "the north entrance", "the south entrance", "the main entrance",
    "the east wing", "the west wing", "the conference center", "the break room", "the kitchen", "the chapel",
    "the gymnasium", "the courtyard", "the patio", "the theater", "the ballroom", "the security office",
    "the main office", "the nurse's office", "the information desk", "the welcome center", "the food court",
    "the fitness center", "the studio", "the warehouse", "the loading dock", "the service desk",
]
ROOMS = (["conference room " + w for w in ONES[:8]] + ["conference room " + l for l in LETTERS] +
         ["room " + c for c in COUNT[:12]] + ["meeting room " + w for w in ONES[:5]] +
         ["classroom " + w for w in ONES[:6]] + ["studio " + l for l in LETTERS[:3]])
FLOORS = ["the " + o + " floor" for o in ORDINAL[:8]] + ["the ground floor", "the lower level", "the upper level",
                                                          "the basement", "the mezzanine"]
EVENTS = [
    "the meeting", "the presentation", "the training session", "the workshop", "the seminar", "the class",
    "the service", "the concert", "the game", "the tour", "the lunch", "the reception", "the ceremony",
    "the keynote", "the conference", "the webinar", "the yoga class", "the spin class", "the swim lesson",
    "the staff meeting", "the town hall", "the orientation", "the open house", "the performance", "the show",
    "the morning session", "the afternoon session", "the evening program", "the award ceremony", "the fire drill",
]
GREET = ["Attention please.", "Attention everyone.", "Good morning everyone.", "Good afternoon everyone.",
         "Good evening everyone.", "Ladies and gentlemen,", "May I have your attention please.", "Hello everyone.",
         "Good morning.", "Good afternoon.", "Good evening.", "Excuse me, everyone.", "Pardon the interruption."]
THANKS = ["Thank you.", "Thank you for your patience.", "Thank you for your cooperation.",
          "Thank you for your attention.", "Thank you for visiting.", "Thank you for coming.",
          "We apologize for any inconvenience.", "We appreciate your patience.", "Have a great day.",
          "Have a good evening.", "Enjoy your day.", "Thank you very much."]
FIRST = ["john", "mary", "james", "patricia", "robert", "jennifer", "michael", "linda", "william", "elizabeth",
         "david", "barbara", "richard", "susan", "joseph", "jessica", "thomas", "sarah", "charles", "karen",
         "daniel", "nancy", "matthew", "lisa", "anthony", "betty", "mark", "sandra", "paul", "ashley", "steven",
         "emily", "andrew", "michelle", "joshua", "amanda", "kevin", "melissa", "brian", "rachel", "chris", "laura",
         "ryan", "anna", "eric", "megan", "jacob", "olivia", "tyler", "grace", "pierce", "alex", "sam", "jordan"]
LAST = ["smith", "johnson", "williams", "brown", "jones", "garcia", "miller", "davis", "rodriguez", "martinez",
        "wilson", "anderson", "taylor", "thomas", "moore", "jackson", "martin", "lee", "thompson", "white",
        "harris", "clark", "lewis", "walker", "hall", "allen", "young", "king", "wright", "scott", "green", "baker"]
ROLES = ["a manager", "a supervisor", "security", "maintenance", "housekeeping", "the front desk", "a nurse",
         "a lifeguard", "the duty manager", "customer service", "the operations team", "the facilities team",
         "an attendant", "the on call technician", "the event staff", "the shift lead"]
VEHICLES = ["a white sedan", "a black truck", "a silver minivan", "a blue pickup truck", "a red car", "a gray suv"]


def pick(r, xs):
    return r.choice(xs)


def time_phrase(r):
    h = pick(r, ONES)
    m = pick(r, MINUTES)
    return h + " " + m + ("" if m == "o'clock" and r.random() < 0.5 else " " + pick(r, DAYPART))


def name(r):
    return pick(r, FIRST) + " " + pick(r, LAST)


def where(r):
    x = r.random()
    if x < 0.5:
        return pick(r, PLACES)
    if x < 0.8:
        return pick(r, ROOMS)
    return pick(r, ROOMS) + " on " + pick(r, FLOORS)


TEMPLATES = [
    lambda r: "The building will close at %s." % time_phrase(r),
    lambda r: "The building will close in %s." % pick(r, DURATIONS),
    lambda r: "%s will close in %s." % (pick(r, PLACES).capitalize(), pick(r, DURATIONS)),
    lambda r: "%s will close at %s." % (pick(r, PLACES).capitalize(), time_phrase(r)),
    lambda r: "%s will open at %s." % (pick(r, PLACES).capitalize(), time_phrase(r)),
    lambda r: "%s is now open." % pick(r, PLACES).capitalize(),
    lambda r: "%s is now closed." % pick(r, PLACES).capitalize(),
    lambda r: "%s will begin in %s." % (pick(r, EVENTS).capitalize(), pick(r, DURATIONS)),
    lambda r: "%s will begin at %s in %s." % (pick(r, EVENTS).capitalize(), time_phrase(r), where(r)),
    lambda r: "%s will start in %s, in %s." % (pick(r, EVENTS).capitalize(), pick(r, DURATIONS), where(r)),
    lambda r: "%s is about to begin in %s." % (pick(r, EVENTS).capitalize(), where(r)),
    lambda r: "%s has been moved to %s." % (pick(r, EVENTS).capitalize(), where(r)),
    lambda r: "%s has been cancelled." % pick(r, EVENTS).capitalize(),
    lambda r: "%s has been postponed until %s." % (pick(r, EVENTS).capitalize(), pick(r, DAYS)),
    lambda r: "%s will now take place in %s." % (pick(r, EVENTS).capitalize(), where(r)),
    lambda r: "Please make your way to %s." % where(r),
    lambda r: "Please proceed to %s." % where(r),
    lambda r: "Please proceed to the nearest exit.",
    lambda r: "Please make your way to the nearest exit.",
    lambda r: "Please report to %s." % where(r),
    lambda r: "Please return to %s." % where(r),
    lambda r: "Please remain calm and follow the instructions of %s." % pick(r, ROLES),
    lambda r: "%s, please come to %s." % (name(r).title(), where(r)),
    lambda r: "Would %s please come to %s." % (name(r).title(), where(r)),
    lambda r: "Paging %s. Please contact %s." % (name(r).title(), pick(r, ROLES)),
    lambda r: "%s is needed in %s." % (pick(r, ROLES).capitalize(), where(r)),
    lambda r: "Will the owner of %s please return to your vehicle." % pick(r, VEHICLES),
    lambda r: "This is a fire drill. Please leave the building using the nearest exit.",
    lambda r: "This is not a drill. Please evacuate the building immediately.",
    lambda r: "Please do not use the elevators. Use the stairs.",
    lambda r: "The fire alarm has been activated. Please evacuate the building.",
    lambda r: "The emergency is over. You may now return to the building.",
    lambda r: "The all clear has been given. Thank you for your cooperation.",
    lambda r: "Please shelter in place until further notice.",
    lambda r: "Due to severe weather, %s will close at %s." % (pick(r, PLACES), time_phrase(r)),
    lambda r: "Due to maintenance, %s is closed until %s." % (pick(r, PLACES), pick(r, DAYS)),
    lambda r: "Due to a scheduling conflict, %s has been moved to %s." % (pick(r, EVENTS), where(r)),
    lambda r: "Lunch is now being served in %s." % pick(r, PLACES),
    lambda r: "Dinner will be served at %s in %s." % (time_phrase(r), pick(r, PLACES)),
    lambda r: "The next tour will leave from %s in %s." % (pick(r, PLACES), pick(r, DURATIONS)),
    lambda r: "There are %s seats left for %s." % (pick(r, COUNT), pick(r, EVENTS)),
    lambda r: "The parking garage is full. Please use %s." % pick(r, PLACES),
    lambda r: "As a reminder, %s starts at %s." % (pick(r, EVENTS), time_phrase(r)),
    lambda r: "Just a reminder that %s will close in %s." % (pick(r, PLACES), pick(r, DURATIONS)),
    lambda r: "This is your %s minute warning." % pick(r, ["five", "ten", "fifteen", "thirty", "one", "two"]),
    lambda r: "We will be closing in %s. Please make your final purchases." % pick(r, DURATIONS),
    lambda r: "Visiting hours will end at %s." % time_phrase(r),
    lambda r: "%s is located on %s." % (pick(r, PLACES).capitalize(), pick(r, FLOORS)),
    lambda r: "Restrooms are located near %s." % pick(r, PLACES),
    lambda r: "For your safety, please keep %s clear." % pick(r, ["all exits", "the hallways", "the doorways",
                                                                    "the stairways", "the aisles"]),
    lambda r: "Smoking is not permitted anywhere in the building.",
    lambda r: "Please silence your phones. %s will begin shortly." % pick(r, EVENTS).capitalize(),
    lambda r: "The %s session will begin at %s." % (pick(r, ["morning", "afternoon", "evening", "next"]), time_phrase(r)),
    lambda r: "Today is %s, and %s will close at %s." % (pick(r, DAYS), pick(r, PLACES), time_phrase(r)),
    lambda r: "On %s, %s will open at %s." % (pick(r, DAYS), pick(r, PLACES), time_phrase(r)),
    lambda r: "If you need assistance, please contact %s." % pick(r, ROLES),
    lambda r: "If you have any questions, please visit %s." % pick(r, PLACES),
    lambda r: "Lost items can be picked up at %s." % pick(r, PLACES),
    lambda r: "A child has been found and is waiting at %s." % pick(r, PLACES),
    lambda r: "The %s floor is now closed for cleaning." % pick(r, ORDINAL[:6]),
    lambda r: "Gate %s is now boarding." % pick(r, COUNT[:15]),
    lambda r: "Bus number %s will depart in %s." % (pick(r, COUNT[:20]), pick(r, DURATIONS)),
    lambda r: "Group %s, please make your way to %s." % (pick(r, COUNT[:10]), where(r)),
    lambda r: "Team %s, your table is ready." % pick(r, COUNT[:10]),
    lambda r: "Order number %s is ready for pickup." % pick(r, COUNT),
    lambda r: "The temperature outside is %s degrees." % pick(r, COUNT[:14] + ["seventy", "eighty", "ninety"]),
    lambda r: "Congratulations to %s on %s years of service." % (name(r).title(), pick(r, COUNT[:12])),
    lambda r: "Please welcome our guest speaker, %s." % name(r).title(),
    lambda r: "We will now take a %s break." % pick(r, ["five minute", "ten minute", "fifteen minute", "short", "lunch"]),
    lambda r: "Please take your seats. %s is about to begin." % pick(r, EVENTS).capitalize(),
    lambda r: "The doors will open at %s." % time_phrase(r),
    lambda r: "Check out time is at %s." % time_phrase(r),
    lambda r: "Breakfast is served from %s until %s." % (time_phrase(r), time_phrase(r)),
    lambda r: "The pool will close for a safety break in %s." % pick(r, DURATIONS),
    lambda r: "All swimmers, please clear the pool.",
    lambda r: "The gym will be closed on %s for maintenance." % pick(r, DAYS),
    lambda r: "School will be dismissed at %s today." % time_phrase(r),
    lambda r: "Students, please return to your classrooms.",
    lambda r: "Teachers, please check your email for an important update.",
    lambda r: "Staff, please report to %s for a brief meeting." % where(r),
    lambda r: "All employees, please gather in %s." % where(r),
    lambda r: "Visitors, please sign in at %s." % pick(r, PLACES),
    lambda r: "The store will close in %s. Please bring your items to the registers." % pick(r, DURATIONS),
    lambda r: "Customer service is available at %s." % pick(r, PLACES),
    lambda r: "Please remember to take all of your belongings with you.",
    lambda r: "Please do not leave your bags unattended.",
    lambda r: "Masks are available at %s." % pick(r, PLACES),
    lambda r: "Wireless internet is available throughout the building.",
    lambda r: "The password is printed at %s." % pick(r, PLACES),
    lambda r: "There will be a brief power outage at %s." % time_phrase(r),
    lambda r: "The elevators are out of service. Please use the stairs.",
    lambda r: "The north stairway is closed. Please use the south stairway.",
    lambda r: "The %s exit is closed. Please use %s." % (pick(r, ["north", "south", "east", "west", "main"]), pick(r, PLACES)),
]


def build_corpus(n=6000, seed=1, extra_path=None):
    """n sentence groups (a greeting / body / closing mix, like a real announcement), no duplicates"""
    r = random.Random(seed)
    out = []
    seen = set()
    if extra_path:
        with open(extra_path, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if line and line not in seen:
                    seen.add(line)
                    out.append(line)
    tries = 0
    while len(out) < n and tries < n * 20:
        tries += 1
        parts = []
        if r.random() < 0.35:
            parts.append(pick(r, GREET))
        parts.append(pick(r, TEMPLATES)(r))
        if r.random() < 0.25:
            parts.append(pick(r, TEMPLATES)(r))
        if r.random() < 0.3:
            parts.append(pick(r, THANKS))
        s = parts[0]
        for p in parts[1:]:
            s += " " + (p[0].lower() + p[1:] if s.endswith(",") else p)
        s = re.sub(r"\s+", " ", s).strip()
        s = s[0].upper() + s[1:]
        if s not in seen:
            seen.add(s)
            out.append(s)
    return out


if __name__ == "__main__":
    for s in build_corpus(20, seed=3):
        print(s)
