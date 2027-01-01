import Foundation

extension FactLanguage {
    /// A list of words with the same value.
    private static func list(_ words: String, _ value: String = "") -> [String: String] {
        Dictionary(words.split(separator: " ").map { (String($0), value) }, uniquingKeysWith: { first, _ in first })
    }

    private static func joined(_ parts: [String: String]...) -> [String: String] {
        parts.reduce(into: [:]) { $0.merge($1) { first, _ in first } }
    }

    /// "eye: eye eyes; hand: hand hands"
    private static func forms(_ text: String) -> [String: String] {
        text.split(separator: ";").reduce(into: [:]) { result, row in
            let parts = row.split(separator: ":")
            for word in parts[1].split(separator: " ") { result[String(word)] = parts[0].trimmingCharacters(in: .whitespaces) }
        }
    }

    private static func families(_ text: String) -> [String: Set<String>] {
        text.split(separator: ";").reduce(into: [:]) { result, row in
            let parts = row.split(separator: ":")
            for word in parts[0].split(separator: " ") { result[String(word)] = Set(parts[1].split(separator: " ").map(String.init)) }
        }
    }

    private static let bodyParts = forms("""
        eye: eye eyes eyed; hair: hair haired; beard: beard; moustache: moustache mustache; face: face; nose: nose; mouth: mouth; lip: lip lips; \
        tooth: tooth teeth; chin: chin; cheek: cheek cheeks; brow: brow brows eyebrow eyebrows; ear: ear ears; skin: skin; neck: neck; \
        shoulder: shoulder shoulders; arm: arm arms; hand: hand hands handed; finger: finger fingers; nail: nail nails; chest: chest; back: back; \
        leg: leg legs; knee: knee knees; foot: feet; voice: voice
        """)

    private static let sides = families("left: left; right: right")

    public static let english = FactLanguage(
        code: "en",
        words: [
            // MARK: Who

            // The value is the group a pronoun belongs to. People are known by theirs from how the book uses it.
            "subject": ["he": "he", "she": "she", "i": "i", "it": "it", "we": "we", "they": "they", "you": "you", "who": "who"],
            "possessive": ["his": "he", "her": "she", "my": "i", "its": "it", "our": "we", "their": "they", "your": "you"],
            "object": ["him": "he", "her": "she", "himself": "he", "herself": "she"],
            // Whoever tells the story. "Mine" is left out, because it may be one to dig in.
            "narrator": list("i me my myself"),
            // Beings nobody has named. After one of these, "she" may be somebody else. The value is the pronoun they take, if clear.
            "someone": joined(
                list("man boy lad father brother son uncle nephew grandfather husband widower king prince lord gentleman monk", "he"),
                list("woman girl lass mother sister daughter aunt niece grandmother wife widow queen princess lady nun", "she"),
                list("person child baby friend neighbour neighbor stranger doctor captain priest teacher sergeant officer cousin colleague "
                    + "driver nurse servant cook clerk guard soldier cat dog horse bird doll statue somebody someone")
            ),
            // Words that may stand before a name without making it another.
            "beforeName": list("old young poor little dear big"),
            // Capitals that are nobody's name.
            "calendar": list("january february march april may june july august september october november december "
                + "monday tuesday wednesday thursday friday saturday sunday christmas easter god"),

            // MARK: How it is said

            "speak": list("said says asked asks replied answered told called shouted whispered lied added cried murmured muttered explained "
                + "insisted agreed admitted laughed"),
            // What follows is somebody's word for it.
            "claim": list("said says say tell told tells claimed claims thought thinks believed believes insisted swore lied pretended felt guessed "
                + "supposed heard hears knew rumour rumor rumoured rumored supposedly apparently allegedly reportedly gossip according"),
            "so": list("so"),
            // Nothing in a sentence with one of these is told as so.
            "unreal": list("if unless will shall can cannot would could might should must maybe perhaps possibly probably wish wished wishes pretend pretended pretending "
                + "seemed seems seem appeared appears imagine imagined suppose supposed hoped hopes almost nearly"),
            "not": list("not no never nobody none neither nor nothing without hardly scarcely"),
            // What stands before one of these is told, even if somebody's word for something comes after: "he sang when he thought".
            "turn": list("when while because until although though but whenever before after"),
            // The phrase before one of these stands, and what comes after is only a comparison.
            "like": list("like as than"),
            "as": list("as"),
            "earlier": list("once formerly previously originally then"),
            "used": list("used"),

            // MARK: Who tells it

            // What somebody writes, so that a heading with one of these may say who tells what follows: "Ilse's diary".
            "writing": list("diary journal letter letters telegram note notes memorandum memoir memoirs log logbook notebook statement confession testimony "
                + "deposition account narrative report postcard message gazette newspaper cutting interview"),
            // "Continued by the doctor"
            "toldBy": list("told narrated continued resumed related"),
            "resumed": list("resumed"),
            "by": list("by"),
            // The small words of a heading. A line with any other that has no capital is a sentence.
            "inHeading": list("a an the of from to by in on at and for with left kept written sent told narrated continued resumed related no"),
            // "My name is Tobin." "They call me Tobin."
            "name": list("name"),
            "call": list("call calls called christened"),

            // MARK: Small words

            // "Been" says that it was so before.
            "be": list("was is were are am be").merging(["been": "earlier"]) { one, _ in one },
            "shortBe": list("m s re"),
            "have": list("had has have d ve"),
            "do": list("did does do"),
            "there": list("there"),
            "adverb": list("very quite rather still already always often usually now also just only too really so once then never not hardly "
                + "almost nearly even perhaps both much far again long ever even not generally mostly all"),
            "often": list("always usually often generally normally every each"),
            "never": list("never"),
            "every": list("every each"),
            "span": list("day night morning afternoon evening week month year spring summer autumn winter monday tuesday wednesday thursday "
                + "friday saturday sunday christmas easter"),
            "ending": ["ing": "going", "ed": "past", "ly": "how"],
            "article": list("a an the"),
            // "The captain" is somebody known. After "was", it says something new only with a job or a tie.
            "definite": list("the"),
            "number": list("one two three four five six seven eight nine ten eleven twelve several many few some"),
            "one": list("one"),
            "and": list("and or"),
            "with": list("with"),
            "place": list("in inside at within on above over near behind beside by under of"),
            "in": list("in inside at within of"),
            "from": list("from"),
            "to": list("to"),
            "of": list("of"),
            "born": list("born raised"),
            // Somebody who does something "in Larkhouse" is there, and so is whoever "reached" it, or "went" to it.
            "atPlace": list("in into inside at through throughout across near outside around"),
            "reach": list("reached reaches entered enters left leaves crossed crosses visited visits"),
            "go": list("went goes came comes walked walks ran runs drove drives rode rides sailed sails climbed climbs hurried hurries hastened hastens rushed rushes travelled traveled travels returned returns got gets"),
            // With one of these the place is only looked at, thought of, told about, or part of what somebody is.
            "elsewhere": list("about of from for looked looks stared stares pointed points remembered remembers recalled recalls dreamed dreamt dreams missed "
                + "misses read reads wrote writes lived lives worked works born raised grew grows used"),
            // What somebody does for years, wherever they are at the moment.
            "lasting": list("lived lives worked works grew grows used owned owns loved loves hated hates feared fears wrote writes died dies"),
            "became": list("became become becomes"),
            // After one of these stands somebody it isn't true of. "But" is one only after a word for everybody.
            "except": list("except save unlike excluding besides"),
            "but": list("but"),
            "everybody": list("everyone everybody everything all every each any anyone anybody nobody none"),
            "married": list("married"),
            "single": list("unmarried widowed divorced childless"),
            "called": list("called named known"),
            // A phrase ends before one of these.
            "boundary": list("and but or who which that because while when where like as than until till since so although though if "
                + "before after whom whose for yet"),
            // After these, somebody or something else may do something: "and the stove ticked".
            "newClause": list("and but because when while so that where until as"),
            // What stands around the thing itself: "a gold tooth in front".
            "preposition": list("in on at of with from under over above across along around behind beside between by near into onto to for about "
                + "through down up below inside outside"),
            // Dropped from the end of a phrase.
            "filler": list("now then again too also still today tonight there here instead already"),
            // After "had", these are part of the verb.
            "participle": list("been kept sold come gone seen lost taken left made put told known grown given found thought brought bought heard "
                + "held run begun become written drunk eaten fallen flown forgotten gotten hidden ridden risen spoken stolen sworn thrown woken worn "
                + "won built caught cut done drawn driven fought hit hung hurt laid led let meant met paid read said sat sent set shot shut slept "
                + "spent stood struck taught torn understood got had spoken lied died tied"),
            "measure": list("foot feet metre metres meter meters"),

            // MARK: People

            "bodyPart": bodyParts,
            "mark": joined(
                list("scar scars freckles freckle tattoo wrinkles birthmark dimple dimples mole tan stubble whiskers plait plaits braid braids fringe", "looks"),
                list("limp stammer stutter lisp cough burn bruise wound injury fever squint tremor illness disease asthma cold", "body")
            ),
            "kin": forms("""
                mother: mother mum mom mama mothers; father: father dad papa daddy; sister: sister sisters; brother: brother brothers; daughter: daughter daughters; \
                son: son sons; wife: wife; husband: husband; widow: widow; widower: widower; aunt: aunt aunts; uncle: uncle uncles; cousin: cousin cousins; \
                nephew: nephew nephews; niece: niece nieces; grandmother: grandmother granny grandma; grandfather: grandfather grandpa; \
                child: children; parent: parents; twin: twin twins; orphan: orphan; bride: bride; groom: bridegroom; fiancé: fiancé fiancée; \
                grandson: grandson; granddaughter: granddaughter; stepmother: stepmother; stepfather: stepfather
                """),
            // Beside describing words and numbers, all that a plain statement has before the word for a relative: which one it is.
            "whichOne": list("elder eldest older oldest younger youngest first second third middle only late own twin half full step foster adopted adoptive "
                + "surviving remaining maternal paternal widowed married unmarried"),
            // To have one of these at all says how somebody looks.
            "beard": list("beard moustache mustache"),
            "clothes": list("coat coats overcoat jacket hat cap scarf scarves gloves boots shoes shirt dress skirt suit trousers apron uniform spectacles "
                + "glasses ring earrings necklace veil cloak shawl tie waistcoat jumper sweater stockings slippers nightshirt"),
            "being": list("man woman boy girl child lad lass person creature fellow lady gentleman"),
            "job": list("actor actress admiral architect artist astronomer baker barber blacksmith bookbinder bookseller builder butcher butler captain "
                + "caretaker carpenter clerk clockmaker coachman cobbler constable cook dancer dentist detective director diver doctor dressmaker driver "
                + "editor engineer farmer ferryman fisherman gardener glassblower governess guard hairdresser harbourmaster hunter innkeeper inspector "
                + "jeweller joiner journalist judge knight labourer laundress lawyer librarian maid mason master mayor mechanic merchant midwife miller miner "
                + "minister monk musician nun nurse officer painter pharmacist photographer physician pilot plumber poet policeman porter postman potter "
                + "priest printer professor sailor schoolteacher scientist sculptor seamstress secretary sergeant servant shepherd shopkeeper singer smith "
                + "soldier spy steward student surgeon surveyor tailor teacher thief translator vet waiter waitress watchmaker weaver writer"),
            // How somebody or something looks for good. What passes, such as "wet", is left out on purpose. "Flat" and the like
            // describe a place or a part of the body, but "he was flat" or "broken" is about something else.
            "describing": joined(list("low high steep flat wooden stone brick iron tin glass marble tiled thatched "
                + "broken crooked hooked missing false bare gold golden silver bushy new modern", "thing"),
                list("tall short small big large huge enormous tiny thin fat slim slender stout round square broad wide narrow long "
                + "thick bald bearded pretty beautiful handsome ugly plain pale dark fair curly straight wavy freckled "
                + "wrinkled bony plump stocky heavy wiry lean gaunt blue-eyed shaggy cropped shaven old ancient young")),
            "colour": list("green brown blue grey gray black white red blond blonde fair ginger auburn golden yellow orange purple pink hazel amber "
                + "copper silver violet turquoise crimson scarlet"),
            // These say how somebody is just now, or nothing about how a part of the body looks.
            "passing": list("sure glad sorry afraid happy unhappy ready able unable about late early alone right wrong angry pleased surprised silent "
                + "aware certain content wet cold warm hot tired open closed shut empty free own other left first second both two trembling shaking dirty clean dry"),
            // Verbs that say how things are, with the kind they show. After a "?" stand the kinds a model may choose from.
            "state": joined(
                list("lived lives live", "home"), list("worked works work", "work"), list("wore wears wear", "looks"),
                list("owned owns own", "belongings"), list("limped limps stammered stammers stuttered stutters lisped", "body"),
                list("carried carries", "?belongings"), list("kept keeps", "?work belongings"), list("slept sleeps", "?home"),
                list("collected collects smoked smokes", "?habits")
            ),
            // Whoever does one of these does nothing to anybody else.
            "posture": list("stood stands sat sits lay lies leaned leant leans knelt kneels crouched crouches stooped stoops waited waits paused pauses"),
            "built": list("built"),
            "came": list("came comes come"), "grew": list("grew grown"), "up": list("up"),
            "living": list("living"),
            "for": list("for"),
            "workplace": list("as at in for on"),
            // Dyeing is a fact of its own, and it explains a new colour.
            "dye": list("dyed bleached"),

            // MARK: Places

            "placeType": list("house building village town city island farm inn hotel church chapel castle tower room hall hut shed cottage cabin "
                + "palace school shop station street square harbour harbor port valley hill mountain forest wood field garden yard cellar attic "
                + "kitchen library mill factory bridge ruin temple prison hospital camp desert lake river bay capital hamlet suburb box"),
            // The value is the kind.
            "partOfPlace": joined(
                list("door doors window windows roof wall walls floor floors ceiling tower chimney gate shutters staircase stairs", "look"),
                list("room rooms bath bathroom kitchen cellar attic stove table chair chairs bed beds shelf shelves", "holds")
            ),
            "sense": joined(
                list("smelled smelt smells smell stank stinks reeked reeks scent scented stench odour odor", "smell"),
                list("creaked creaks hummed hums rang rings echoed echoes rattled rattles drummed roared roars murmured thudded clattered buzzed howled "
                    + "whistled ticked ticks knocked clanged rumbled noise noises noisy silence silent quiet loud sound sounds hum echo", "sound"),
                list("light lights lamp lamps lantern candle dark darkness dim bright gloom gloomy shadow shadows shady sunlight sunlit moonlight lit unlit", "light")
            ),
            "smellVerb": list("smelled smelt smells smell stank stinks reeked reeks"),
        ],
        contrasts: [
            Contrast(
                things: ["eye"],
                values: families("green: green; hazel: green brown; brown: brown dark; amber: brown; dark: dark; black: dark; blue: blue; "
                    + "grey gray: blue; violet: blue; turquoise: blue green"),
                alwaysChangedBy: ["lens", "lenses", "contacts"]
            ),
            Contrast(
                things: ["hair", "beard", "moustache"],
                values: families("blond blonde fair golden yellow: fair; copper ginger red: red; auburn: red brown; brown: brown dark fair; "
                    + "black dark: dark; grey gray white silver: grey"),
                changedBy: ["shaved", "cropped", "coloured", "colored", "turned", "gone", "sun"],
                alwaysChangedBy: ["dyed", "dye", "bleached", "wig", "hairdresser", "barber"],
                comesWithTime: ["grey"]
            ),
            // One scar, on two sides of the body.
            Contrast(things: ["scar", "limp", "tattoo", "birthmark", "patch"], beside: Set(bodyParts.values), values: sides, changedBy: ["scars", "another", "second", "both"]),
        ]
    )
}
