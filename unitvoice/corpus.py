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

__version__ = "0.2.0.0"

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


# 0.2: wider fillers and free-standing sentences, so the phone inventory covers everyday speech (names, food,
# sports, school, health care, worship, retail, transit, weather) and not only the templates above.
FOODS = ["tacos", "pizza", "grilled chicken", "pasta", "salad", "hamburgers", "hot dogs", "soup and sandwiches",
         "fried rice", "barbecue", "pancakes", "waffles", "chili", "enchiladas", "fish and chips", "lasagna",
         "turkey and stuffing", "cookies", "ice cream", "coffee and donuts", "fresh fruit", "bagels", "nachos"]
SPORTS = ["soccer", "football", "basketball", "baseball", "softball", "volleyball", "hockey", "lacrosse", "tennis",
          "golf", "swim", "track", "wrestling", "cross country", "cheer", "dance", "robotics", "chess", "debate"]
LEVELS = ["varsity", "junior varsity", "freshman", "middle school", "boys", "girls", "intramural"]
HOLIDAYS = ["Thanksgiving", "Christmas", "New Year's Day", "Memorial Day", "Labor Day", "Independence Day",
            "Martin Luther King Day", "Presidents Day", "Veterans Day", "Easter", "spring break", "winter break"]
MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
          "November", "December"]
FIRST2 = ["angela", "maria", "jose", "luis", "carlos", "sofia", "isabella", "mia", "ethan", "noah", "liam", "lucas",
          "aiden", "chloe", "zoe", "nathan", "hannah", "victoria", "gabriel", "samuel", "benjamin", "elijah",
          "dylan", "evelyn", "abigail", "harper", "aaliyah", "jamal", "darnell", "keisha", "priya", "raj", "wei",
          "mei", "hiroshi", "yuki", "ahmed", "fatima", "omar", "layla", "ivan", "olga", "fernando", "lucia"]
LAST2 = ["ruiz", "hernandez", "lopez", "gonzalez", "perez", "sanchez", "ramirez", "torres", "flores", "rivera",
         "nguyen", "kim", "patel", "singh", "chen", "wang", "nakamura", "tanaka", "khan", "ali", "cohen",
         "murphy", "o'brien", "kelly", "sullivan", "russo", "rossi", "schmidt", "mueller", "johansson", "novak",
         "kowalski", "petrov", "okafor", "mensah", "adams", "baker", "carter", "mitchell", "roberts", "turner",
         "phillips", "campbell", "parker", "evans", "edwards", "collins", "stewart", "morris", "reed", "cook"]
TITLES = ["Doctor", "Mister", "Miss", "Missus", "Professor", "Coach", "Pastor", "Father", "Officer", "Nurse"]


def name2(r):
    return (pick(r, FIRST + FIRST2) + " " + pick(r, LAST + LAST2)).title()


TEMPLATES += [
    lambda r: "Will the parent of %s please come to the front office." % name2(r),
    lambda r: "%s %s, please call extension %s." % (pick(r, TITLES), name2(r).split()[1], pick(r, COUNT[:20])),
    lambda r: "Please welcome our keynote speaker, %s %s, to the stage." % (pick(r, TITLES), name2(r)),
    lambda r: "Today for lunch, the cafeteria is serving %s and %s." % (pick(r, FOODS), pick(r, FOODS)),
    lambda r: "Congratulations to the %s %s team on winning the %s." % (pick(r, LEVELS), pick(r, SPORTS),
                                                                       pick(r, ["state championship", "district title",
                                                                                "conference final", "tournament",
                                                                                "game last night"])),
    lambda r: "The %s game against %s has been moved to %s." % (pick(r, SPORTS), name2(r).split()[1].title() + " High",
                                                                pick(r, DAYS).title()),
    lambda r: "The office will be closed on %s for %s." % (pick(r, DAYS).title(), pick(r, HOLIDAYS)),
    lambda r: "School will be closed from %s through %s for %s." % (pick(r, DAYS).title(), pick(r, DAYS).title(),
                                                                     pick(r, HOLIDAYS)),
    lambda r: "Registration for %s opens on %s %s." % (pick(r, ["summer camp", "fall sports", "the spring league",
                                                                "swim lessons", "the after school program"]),
                                                       pick(r, MONTHS), pick(r, ORDINAL)),
    lambda r: "%s, your table for %s is ready." % (name2(r), pick(r, COUNT[:8])),
    lambda r: "%s, your order is ready at the counter." % name2(r),
    lambda r: "%s, your prescription is ready at the pharmacy window." % name2(r),
    lambda r: "Code %s, %s. Code %s, %s." % ((lambda c, w: (c, w, c, w))(pick(r, ["blue", "red", "gray", "silver",
                                                                                "orange", "yellow"]), where(r))),
    lambda r: "Flight %s to %s is now boarding at gate %s." % (pick(r, COUNT), pick(r, CITIES), pick(r, COUNT[:20])),
    lambda r: "The train to %s will depart from track %s." % (pick(r, CITIES), pick(r, COUNT[:12])),
    lambda r: "The %s service will begin in %s in the %s." % (pick(r, ["worship", "morning", "evening", "memorial",
                                                                     "prayer"]), pick(r, DURATIONS),
                                                            pick(r, ["sanctuary", "chapel", "fellowship hall"])),
    lambda r: "A %s warning is in effect until %s." % (pick(r, ["tornado", "severe thunderstorm", "flash flood",
                                                               "winter storm", "heat"]), time_phrase(r)),
    lambda r: "Shoppers, today only, %s are %s percent off in %s." % (
        pick(r, ["all shoes", "kitchen appliances", "winter coats", "school supplies", "televisions", "toys"]),
        pick(r, ["ten", "twenty", "twenty five", "thirty", "forty", "fifty"]),
        pick(r, ["aisle " + c for c in COUNT[:12]] + ["the back of the store", "the garden center"])),
    lambda r: "The %s will be held in %s on %s %s at %s." % (pick(r, ["blood drive", "book fair", "bake sale",
                                                                    "science fair", "job fair", "talent show",
                                                                    "spring concert", "graduation rehearsal"]),
                                                           where(r), pick(r, MONTHS), pick(r, ORDINAL),
                                                           time_phrase(r)),
]
CITIES = ["Chicago", "Atlanta", "Dallas", "Denver", "Boston", "Seattle", "Phoenix", "Miami", "Nashville", "Orlando",
          "Houston", "Austin", "Charlotte", "Philadelphia", "San Diego", "Las Vegas", "New York", "Los Angeles"]

# free-standing sentences: everyday announcement speech outside the templates
GENERAL = """
This is a lockdown. Lock doors, turn off lights, and remain silent until further notice.
This is a lockout. All exterior doors are locked, and classes will continue as normal.
Please hold all questions until the end of the presentation.
We are experiencing technical difficulties. Please stand by.
The parking lot will be repaved this weekend, so please park on the street.
Please be careful, the floors are wet near the main entrance.
Do not run in the hallways, and please keep to the right.
Thank you for shopping with us today. We hope to see you again soon.
Our clearance sale continues through the weekend, with new markdowns every day.
Please remember to wash your hands before returning to work.
Flu shots are available in the nurse's office every Tuesday and Thursday morning.
Visitors must wear a badge at all times while in the building.
The quiet study area is located on the second floor, next to the elevators.
Please return all library books by Friday afternoon.
The fitness center will offer free personal training sessions this month.
A reminder that the dress code is business casual for the conference.
The shuttle bus runs every fifteen minutes between the hotel and the convention center.
Complimentary breakfast is served in the lobby from six thirty until nine thirty.
Please do not feed the animals, and stay behind the yellow line.
The fireworks show will begin at dusk over the lake.
Food trucks are parked along the east side of the field.
Please put your phones on silent and enjoy the show.
The concession stand will close at the end of the third quarter.
Please rise for the national anthem.
Please join us in a moment of silence.
Let's give a warm welcome to our graduating seniors and their families.
Report cards will be mailed home next week.
Parent teacher conferences will be held on Thursday evening in the gymnasium.
Buses are running about twenty minutes late this afternoon because of traffic.
Car riders, please wait inside until your name is called.
Walkers are dismissed through the north doors.
The early release schedule is in effect today.
Picture day is tomorrow, so remember to smile.
The spelling bee finals will take place in the library after school.
Yearbooks are on sale now in the main office.
The choir will perform at the holiday concert next Friday.
Practice is cancelled today because of lightning in the area.
All athletes must turn in their physical forms before the first practice.
The weight room is open to students before school.
Please clean up your table before leaving the cafeteria.
The vending machines are out of order. We apologize for the inconvenience.
The hospital cafeteria is open twenty four hours a day.
Visiting hours in the intensive care unit are limited to two guests at a time.
For the comfort of all patients, please keep your voices down.
The pharmacy will close early today at four o'clock.
Please have your insurance card ready at check in.
The chapel is open for quiet prayer and reflection.
The emergency department entrance is on the south side of the building.
The blood drive needs volunteers, so please sign up at the front desk.
Our worship team invites you to stand and sing along.
Childcare is available for children under five in room twelve.
Coffee and refreshments will be served in the fellowship hall after the service.
The youth group will meet in the gym on Wednesday night.
Please silence your cell phones as we prepare for worship.
The store will open one hour late on Sunday for inventory.
Our self checkout lanes are open at the front of the store.
A sales associate is needed in electronics.
Cleanup is needed on aisle seven.
Price checks can be done at any of our scanners.
The garden center has fresh flowers and plants for the season.
Please keep your children with you at all times.
We have a lost child who is looking for their mother near the service desk.
Please return shopping carts to the cart corrals in the parking lot.
The northbound train is running about ten minutes behind schedule.
Please stand clear of the closing doors.
Mind the gap between the train and the platform.
The next stop is Central Station, with connections to the airport.
Please move all the way to the back of the bus.
For your safety, please hold on to the handrail.
Smoking, vaping and open flames are not allowed on the platform.
Unattended bags will be removed and may be destroyed.
Passengers with small children may now board.
Please have your boarding pass and identification ready.
The overhead bins are full, so remaining bags will be checked at the gate.
A severe thunderstorm is approaching from the west.
Please move indoors and stay away from windows.
Lightning has been detected within ten miles. All outdoor activities are suspended.
The heat index today is over one hundred degrees, so please drink plenty of water.
Snow has closed several roads, and the office will open at ten.
A power outage is affecting the east wing. Crews are working to restore service.
The water will be shut off for repairs between noon and two o'clock.
The network will be down for maintenance tonight from ten until midnight.
Please log off your computers before you leave.
The quarterly town hall will be streamed live for remote employees.
Benefits enrollment closes on Friday, so please make your selections soon.
Happy birthday to everyone celebrating this month.
Join us in the break room for cake at three o'clock.
Thank you to our volunteers, who make every event possible.
The raffle winners will be announced at the end of the evening.
Tickets for the gala are available at the box office.
The silent auction closes in fifteen minutes.
The award for employee of the month goes to our facilities team.
The guest wireless network name and password are posted at the front desk.
Please make sure all emergency exits remain clear at all times.
If you see something, say something. Report suspicious activity to security.
The building is equipped with security cameras for your safety.
Please do not prop open any exterior doors.
An ambulance is on the way. Please keep the hallway clear.
A medical emergency is in progress in the lobby. Please avoid the area.
Thank you, and have a wonderful weekend.
""".strip().splitlines()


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
    for line in GENERAL:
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
