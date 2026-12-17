/// Dispositions de clavier multilingues.
class KbLayout {
  final String code, name, locale;
  final List<String> rows; // 3 rangées de lettres
  const KbLayout(this.code, this.name, this.locale, this.rows);
}

const kbLayouts = <String, KbLayout>{
  'fr': KbLayout('fr', 'Français', 'fr_FR', ['azertyuiop', 'qsdfghjklm', 'wxcvbn']),
  'en': KbLayout('en', 'English (US)', 'en_US', ['qwertyuiop', 'asdfghjkl', 'zxcvbnm']),
  'es': KbLayout('es', 'Español', 'es_ES', ['qwertyuiop', 'asdfghjklñ', 'zxcvbnm']),
  'de': KbLayout('de', 'Deutsch', 'de_DE', ['qwertzuiop', 'asdfghjkl', 'yxcvbnm']),
  'it': KbLayout('it', 'Italiano', 'it_IT', ['qwertyuiop', 'asdfghjkl', 'zxcvbnm']),
  'pt': KbLayout('pt', 'Português', 'pt_PT', ['qwertyuiop', 'asdfghjkl', 'zxcvbnm']),
  'nl': KbLayout('nl', 'Nederlands', 'nl_NL', ['qwertyuiop', 'asdfghjkl', 'zxcvbnm']),
};

/// Caractères accessibles par appui long, par langue (clé = lettre de base).
const Map<String, Map<String, String>> kbAccents = {
  'fr': {
    'a': 'àâæä', 'e': 'éèêë', 'i': 'îï', 'o': 'ôœö', 'u': 'ùûü', 'c': 'ç', 'y': 'ÿ',
    'n': 'ñ', "'": '’‘',
  },
  'en': {'a': 'àáâäæã', 'e': 'èéêë', 'i': 'ìíîï', 'o': 'òóôöœø', 'u': 'ùúûü', 'c': 'ç', 'n': 'ñ', 's': 'ß'},
  'es': {'a': 'áà', 'e': 'éè', 'i': 'íï', 'o': 'óò', 'u': 'úü', 'n': 'ñ'},
  'de': {'a': 'äàá', 'o': 'öòó', 'u': 'üùú', 's': 'ß', 'e': 'éè'},
  'it': {'a': 'àá', 'e': 'èé€', 'i': 'ìí', 'o': 'òó', 'u': 'ùú'},
  'pt': {'a': 'áàâãä', 'e': 'éêè', 'i': 'íî', 'o': 'óôõò', 'u': 'úü', 'c': 'ç'},
  'nl': {'a': 'áäà', 'e': 'éëè', 'i': 'íï', 'o': 'óö', 'u': 'úü'},
};

const numberRow = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'];
const numberAlts = {
  '1': '¹½', '2': '²', '3': '³¾', '4': '⁴', '5': '⁵', '6': '⁶', '7': '⁷', '8': '⁸', '9': '⁹', '0': 'º∅',
};

const symbols1 = [
  ['@', '#', '€', '%', '&', '-', '+', '(', ')', '/'],
  ['*', '"', "'", ':', ';', '!', '?', '_', '='],
];
const symbols2 = [
  ['~', '`', '\\', '|', '{', '}', '[', ']', '<', '>'],
  ['£', '¥', '\$', '°', '¿', '¡', '§', '©', '®'],
];
const symbolsRow3a = ['…', '•', '™', '±', '×', '÷', '^'];
const symbolsRow3b = ['«', '»', '“', '”', '„', '‰', '¶'];

const kaomojis = [
  '(╯°□°)╯︵ ┻━┻', '¯\\_(ツ)_/¯', '(ᵔᴥᵔ)', '(づ｡◕‿‿◕｡)づ', '(•‿•)', '(ʘ‿ʘ)', 'ʕ•ᴥ•ʔ', '(≧◡≦)',
  '(¬‿¬)', '(ಥ﹏ಥ)', '(＾▽＾)', '(;´༎ຶД༎ຶ`)', '٩(◕‿◕)۶', '(☞ﾟヮﾟ)☞', '(҂◡_◡)', '\\(^o^)/',
  '(｡♥‿♥｡)', '(-_-)', '(ง •̀_•́)ง', '(҂`_´)',
];

const quickPhrases = {
  'fr': ['Haha 😂', 'Merci !', "J'arrive 🏃", 'Bisous 😘', "Je t'aime ❤️", 'Bravo 🎉', 'OK 👍', 'À tout à l\'heure'],
  'en': ['Haha 😂', 'Thanks!', 'On my way 🏃', 'Love you ❤️', 'Congrats 🎉', 'OK 👍', 'See you soon', 'Call me'],
  'es': ['Jaja 😂', '¡Gracias!', 'Voy 🏃', 'Te quiero ❤️', '¡Felicidades! 🎉', 'Vale 👍', 'Hasta luego'],
  'de': ['Haha 😂', 'Danke!', 'Bin unterwegs 🏃', 'Hab dich lieb ❤️', 'Glückwunsch 🎉', 'OK 👍', 'Bis später'],
  'it': ['Ahah 😂', 'Grazie!', 'Arrivo 🏃', 'Ti voglio bene ❤️', 'Complimenti 🎉', 'Ok 👍', 'A dopo'],
  'pt': ['Haha 😂', 'Obrigado!', 'Estou a chegar 🏃', 'Amo-te ❤️', 'Parabéns 🎉', 'Ok 👍', 'Até logo'],
  'nl': ['Haha 😂', 'Bedankt!', 'Ik kom eraan 🏃', 'Ik hou van je ❤️', 'Gefeliciteerd 🎉', 'Ok 👍', 'Tot zo'],
};

/// Contractions à corriger quand l'apostrophe est oubliée.
const contractions = <String, Map<String, String>>{
  'fr': {
    'jai': "j'ai", 'cest': "c'est", 'quil': "qu'il", 'quils': "qu'ils", 'quelle': 'quelle', 'nest': "n'est",
    'dun': "d'un", 'dune': "d'une", 'sil': "s'il", 'sils': "s'ils", 'jusqua': "jusqu'à", 'lorsquil': "lorsqu'il",
    'jmappelle': "je m'appelle", 'jsuis': 'je suis', 'jvais': 'je vais', 'jveux': 'je veux', 'tas': "t'as",
    'taime': "t'aime", 'jaime': "j'aime", 'jarrive': "j'arrive", 'jattends': "j'attends", 'cetait': "c'était",
    'qu': "qu'", 'ya': 'y a', 'yavait': 'y avait', 'parceque': 'parce que', 'aujourdhui': "aujourd'hui",
    'quest': "qu'est", 'nai': "n'ai", 'navait': "n'avait", 'ny': "n'y", 'daccord': "d'accord", 'dac': "d'ac",
    'tinquiete': "t'inquiète", 'jespere': "j'espère", 'jetais': "j'étais", 'jy': "j'y", 'mais': 'mais',
  },
  'en': {
    'dont': "don't", 'cant': "can't", 'im': "I'm", 'ive': "I've", 'didnt': "didn't", 'doesnt': "doesn't",
    'isnt': "isn't", 'wont': "won't", 'wouldnt': "wouldn't", 'couldnt': "couldn't", 'shouldnt': "shouldn't",
    'thats': "that's", 'whats': "what's", 'theres': "there's", 'youre': "you're", 'theyre': "they're",
    'wasnt': "wasn't", 'arent': "aren't", 'hasnt': "hasn't", 'havent': "haven't", 'hadnt': "hadn't",
    'ill': "I'll", 'id': "I'd", 'youll': "you'll", 'weve': "we've", 'whos': "who's", 'hes': "he's",
    'shes': "she's", 'lets': "let's", 'yall': "y'all", 'i': 'I',
  },
  'it': {'un po': "un po'", 'cose': 'cose', 'unaltra': "un'altra", 'cè': "c'è", 'dellamico': "dell'amico"},
  'es': {},
  'de': {},
  'pt': {},
  'nl': {'zon': "zo'n", 'mn': 'mijn'},
};
