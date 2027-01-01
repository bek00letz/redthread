import Foundation

/// What the plain rules for names know about one language. A table of words and no code, so another language is
/// another value. A language without a table gets by on capitals and what the Mac knows about it.
struct NameLanguage: Sendable {
    /// German writes every noun with a capital, so there a capital says nothing.
    var nounsHaveCapitals = false
    /// "Said Mara", "Mara asked": only somebody does this.
    var speaking: Set<String> = []
    /// "Mara nodded": the same, but only after the name.
    var acting: Set<String> = []
    /// "Mara's hand".
    var belongings: Set<String> = []
    /// "In Vell". "At" and "to" count too, unless a verb of looking or speaking stands before them.
    var inside: Set<String> = []
    /// "At Vell", but not "looked at Mara".
    var at: Set<String> = []
    var aiming: Set<String> = []
    /// "Came from Vell", but not "a letter from Mara".
    var towards: Set<String> = []
    var moving: Set<String> = []
    var articles: Set<String> = []
    /// "Sallow Road". What is also a common surname is in `mayBePlaces`.
    var places: Set<String> = []
    var mayBePlaces: Set<String> = []
    /// "Upper Sallow", "Port Amity".
    var placeOpenings: Set<String> = []
    /// Titles before a name, from `TitleWords`.
    var titles: Set<String> = []
    /// "Mother" and "Papa" are names where they stand alone with a capital.
    var family: Set<String> = []
    /// Never a name, whatever their first letter: pronouns, "Bible".
    var never: Set<String> = []
    /// Peoples and languages. Only a place may be called after one: "English Harbour".
    var peoples: Set<String> = []
    /// Nothing with one of these in it is somebody: "Christmas Eve".
    var feasts: Set<String> = []
    /// "Poor Nell" at the beginning of a sentence is Nell. Inside one, "Old Ruk" is what he is called.
    var describing: Set<String> = []
    /// "Will Mara come?" and "Will Harrow came."
    var helping: Set<String> = []
    /// Joins the two halves of a place: "Hill of Sorrows".
    var of: Set<String> = []
    /// "The Crown and Anchor".
    var and: Set<String> = []
    /// "The" before a name that goes on after a small word: "the Wardens of the North". Empty where capitals don't show such a
    /// name, and then none is looked for.
    var definite: Set<String> = []
    /// Join two halves as well, but far more often two names: "the House in the Pines", "Varna in the Demeter".
    var between: Set<String> = []
    /// What begins with one of these and goes on is neither somebody nor somewhere: "the Battle of Hastings", "the Day of Judgment".
    var things: Set<String> = []
    /// "Climbed the Wardens of the North": only a place comes after it.
    var climbing: Set<String> = []

    /// Whether anything here is about this language.
    var isKnown = false

    /// Whether a word with a small letter may hold two halves of a name together.
    func isJoint(_ word: String) -> Bool { !definite.isEmpty && (of.contains(word) || and.contains(word) || between.contains(word)) }

    func isPlace(_ word: String) -> Bool { places.contains(word) || mayBePlaces.contains(word) }

    static func of(_ language: String) -> NameLanguage {
        let code = String(language.lowercased().prefix { $0 != "-" && $0 != "_" })
        var rules = table[code] ?? NameLanguage()
        rules.isKnown = table[code] != nil
        rules.titles = LanguageRules.titles(in: [code])
        rules.places.formUnion(streets)
        return rules
    }

    /// Streets keep their own language in any book.
    private static let streets: Set<String> = words("strada strasse straße via piazza plaza calle platz ulica utca gasse")

    private static func words(_ text: String) -> Set<String> { Set(text.split(whereSeparator: \.isWhitespace).map(String.init)) }

    private static let table: [String: NameLanguage] = [
        "en": NameLanguage(
            speaking: words("""
                said says asked asks replied answered called cried shouted whispered muttered murmured hissed told added continued \
                agreed exclaimed yelled snapped growled sighed laughed grunted groaned sobbed remarked repeated insisted suggested admitted \
                announced declared demanded inquired enquired protested
                """),
            acting: words("""
                nodded smiled shrugged frowned grinned laughed sighed blinked winced knelt wept swore thought knew felt wondered remembered \
                forgot wanted hoped believed heard listened looked watched stared glanced wiped swallowed hesitated spoke says asks thinks \
                knows wants smiles nods looks laughs shrugs
                """),
            belongings: words("""
                hand hands face eyes eye voice head hair mouth arm arms shoulder shoulders mother father brother sister wife husband son \
                daughter lips fingers coat hat shoes feet knees chest throat breath smile name child children uncle aunt friend cheek
                """),
            inside: words("in into near outside inside throughout beyond through along across"),
            at: ["at"],
            aiming: words("""
                looked looking look looks smiled smiling smile shouted shouting glanced glancing glance stared staring nodded waved laughed \
                laughing yelled pointed pointing gazed gazing back up over down on away threw swore frowned grinned angry
                """),
            towards: words("to from towards toward for around"),
            moving: words("""
                went go going goes gone came come comes coming moved moving move drove drive driving rode ride riding walked walk walking \
                sailed sail sailing travelled traveled travel travelling returned return returning flew fly ran back journey journeyed road way \
                train ferry bus boat left escaped fled home miles far arrived driven taken north south east west down up out
                """),
            articles: ["the", "a", "an"],
            places: words("""
                street road lane avenue square quay pier harbour harbor bay island isle river lake sea mountain mountains valley forest \
                bridge station hotel inn tavern cottage manor abbey cathedral chapel school hospital farm market museum library city town \
                village county pass creek canal strait ocean desert palace airport cemetery club theatre theater café university college \
                prison lodge barracks buildings ridge moor cliff cliffs lighthouse sands shore quarry docks alley terrace crescent
                """),
            mayBePlaces: words("""
                hill hills wood woods priory grange park house hall castle church mill mills court cross gate gardens garden green common water sound \
                point head marsh heath field fields beach row yard ford end grove well wells tower rock falls banks port mount
                """),
            placeOpenings: words("castle upper lower north south east west port mount fort cape lake new saint st great little"),
            family: words("mother father mum mummy mom mommy mama mamma papa dad daddy pa ma grandma grandpa granny gran nana nan grandmother grandfather auntie"),
            never: words("""
                i he she it we you they him her his hers its our ours your yours their theirs me my mine us them who whom whose what which \
                when where why how this that these those here there nobody somebody everybody anybody no-one someone everyone anyone nothing \
                something everything anything one none both neither either each all some any many most few several another other others such \
                and or but if so as than then because while until since though although unless yes no not now never always perhaps maybe oh ah \
                eh well ok okay please thank thanks hello goodbye sorry sir madam ma’am sire yours ladyship lordship majesty highness excellency
                god gods christ jesus heaven hell bible testament koran qur’an torah scripture devil satan internet tv radio \
                chapter part book volume prologue epilogue of from in at on by with to for under over behind beside between below above after \
                before near inside outside two three four five six seven eight nine ten eleven twelve twenty thirty hundred first second third
                """),
            peoples: words("""
                english british scottish american canadian australian austrian belgian swiss european african asian \
                mexican brazilian egyptian argentinian chilean cuban turk turks dane danes swede swedes finn finns pole poles scot scots \
                spaniard spaniards briton britons greek greeks roman romans german germans russian russians italian italians norman normans \
                saxon saxons viking vikings gypsy gypsies jew jews jewish muslim muslims catholic catholics protestant protestants christian \
                christians buddhist hindu irishman frenchman englishman englishwoman scotsman welshman dutchman frenchwoman englishmen \
                frenchmen irishmen americans africans indians indian europeans victorian georgian edwardian celtic celts \
                french irish spanish polish swedish danish norwegian finnish dutch turkish portuguese hungarian czech slovak croatian serbian \
                bulgarian romanian ukrainian hebrew arabic persian chinese japanese korean latin welsh gaelic scotch norwegians austrians \
                belgians hungarians serbs croats bulgarians romanians ukrainians arabs persians australians canadians mexicans brazilians \
                egyptians north south east west northern southern eastern western
                """),
            feasts: words("""
                christmas easter epiphany lent advent pentecost ramadan passover hanukkah halloween michaelmas whitsun sabbath
                """),
            describing: words("""
                poor dear old young good little big great only even once again soon still later suddenly today tomorrow yesterday sometimes \
                tell ask let go come look give take get see leave stop wait help call send bring put keep show find where’s here’s \
                is are was were do does did has have had can could should would shall might must
                """),
            helping: ["will", "may"],
            of: ["of"], and: ["and"], definite: ["the"],
            between: words("in on at under over above below beyond beneath behind beside between by near across"),
            things: words("""
                day days night nights year years month week hour age ages era time season summer winter feast festival war wars battle siege \
                treaty peace act acts law laws bill plan index standard tale tales song songs ballad story stories legend hymn psalm prayer \
                council board ministry department office bank sign end rest some pieces
                """),
            climbing: words("climbed climb climbing climbs scaled scaling ascended ascending descended descending")
        ),
        "de": NameLanguage(
            nounsHaveCapitals: true,
            speaking: words("""
                sagte sagt fragte fragt rief antwortete flüsterte schrie murmelte erwiderte meinte brummte erzählte lachte seufzte \
                entgegnete zischte
                """),
            acting: words("nickte lächelte zuckte dachte wusste schwieg lachte seufzte weinte blickte lauschte"),
            inside: words("in nach bei aus"),
            articles: words("""
                der die das den dem des ein eine einen einem einer eines kein keine keinen keinem keiner mein meine meinen meinem meiner \
                dein deine deinen deinem deiner sein seine seinen seinem seiner ihr ihre ihren ihrem ihrer ihres unser unsere unseren unserem \
                euer eure im am zum zur vom beim ins ans aufs dieser diese dieses diesen diesem jeder jede jedes jeden jedem welcher welche \
                viele alle beide zwei drei vier fünf mehr viel wenig
                """),
            never: words("gott herr herrn frau mutter vater ich du er sie es wir ihr niemand jemand jeder keiner alles nichts ja nein")
        ),
        "fr": NameLanguage(
            speaking: words("dit demanda répondit cria murmura chuchota reprit ajouta lança souffla fit déclara hurla soupira"),
            acting: words("sourit hocha pensa savait regarda rit pleura haussa soupira"),
            inside: words("à vers dans près"), articles: words("le la les un une des du au aux"),
            places: words("rue place hôtel café pont quai"),
            family: words("maman papa mamie papi"),
            never: words("dieu noël pâques je tu il elle on nous vous ils elles ce cela ça qui que quoi personne tout rien oui non bible seigneur")
        ),
        "es": NameLanguage(
            speaking: words("dijo preguntó respondió gritó murmuró susurró contestó añadió exclamó"),
            acting: words("sonrió asintió pensó sabía miró rió lloró"),
            inside: words("en hacia"), articles: words("el la los las un una unos unas del al"),
            places: words("calle plaza"),
            family: words("mamá papá abuela abuelo"),
            never: words("dios navidad yo tú él ella nosotros ellos ellas usted ustedes nadie alguien todo nada sí no biblia")
        ),
        "it": NameLanguage(
            speaking: words("disse chiese rispose gridò mormorò sussurrò aggiunse esclamò"),
            acting: words("sorrise annuì pensò sapeva guardò rise pianse"),
            inside: words("a verso"), articles: words("il lo la i gli le un uno una del della al alla dal dalla nel nella"),
            places: words("via piazza"),
            family: words("mamma papà nonna nonno"),
            never: words("dio natale pasqua io tu lui lei noi voi loro nessuno qualcuno tutto niente sì no bibbia")
        ),
        "pt": NameLanguage(
            speaking: words("disse perguntou respondeu gritou murmurou sussurrou acrescentou exclamou"),
            acting: words("sorriu assentiu pensou sabia olhou riu chorou"),
            inside: words("em para"), articles: words("o a os as um uma do da dos das no na ao à"),
            places: words("rua praça"),
            family: words("mamã mamãe papá papai avó avô"),
            never: words("deus natal páscoa eu tu ele ela nós vós eles elas você vocês ninguém alguém tudo nada sim não bíblia")
        ),
    ]
}
