import '../../models/enums.dart';
import '../model/note.dart';
import 'major_scales.dart';

abstract final class ChordNames {
  static const Map<ChordsNotation, List<List<String>>> validMajorChordNames = {
    ChordsNotation.german: [
      ['C'],
      ['C#', 'Db', 'Des', 'Cis'],
      ['D'],
      ['D#', 'Eb', 'Es', 'Dis'],
      ['E'],
      ['F', 'E#', 'Eis'],
      ['F#', 'Gb', 'Ges', 'Fis'],
      ['G'],
      ['G#', 'Ab', 'As', 'Gis'],
      ['A'],
      ['B', 'A#', 'Ais'],
      ['H', 'Cb', 'Ces'],
    ],
    ChordsNotation.germanIs: [
      ['C'],
      ['Cis', 'Db', 'Des', 'C#'],
      ['D'],
      ['Dis', 'Eb', 'Es', 'D#'],
      ['E'],
      ['F', 'Eis', 'E#'],
      ['Fis', 'Gb', 'Ges', 'F#'],
      ['G'],
      ['Gis', 'Ab', 'As', 'G#'],
      ['A'],
      ['B', 'A#', 'Ais'],
      ['H', 'Cb', 'Ces'],
    ],
    ChordsNotation.english: [
      ['C'],
      ['C#', 'Db'],
      ['D'],
      ['D#', 'Eb'],
      ['E'],
      ['F', 'E#'],
      ['F#', 'Gb'],
      ['G'],
      ['G#', 'Ab'],
      ['A'],
      ['Bb', 'A#'],
      ['B', 'Cb'],
    ],
    ChordsNotation.dutch: [
      ['C'],
      ['Cis', 'Des', 'C#', 'Db'],
      ['D'],
      ['Dis', 'Es', 'D#', 'Eb'],
      ['E'],
      ['F', 'Eis', 'E#'],
      ['Fis', 'Ges', 'F#', 'Gb'],
      ['G'],
      ['Gis', 'As', 'G#', 'Ab'],
      ['A'],
      ['Bes', 'Ais', 'Bb', 'A#'],
      ['B', 'Ces', 'Cb'],
    ],
    ChordsNotation.japanese: [
      ['Ha'],
      ['Ei-ha', 'Hen-ni'],
      ['Ni'],
      ['Ei-ni', 'Hen-ho'],
      ['Ho'],
      ['He', 'Ei-ho'],
      ['Ei-he', 'Hen-to'],
      ['To'],
      ['Ei-to', 'Hen-i'],
      ['I'],
      ['Hen-ro', 'Ei-i'],
      ['Ro', 'Hen-ha'],
    ],
    ChordsNotation.solfege: [
      ['Do', 'DO'],
      ['Do#', 'DO#', 'Reb', 'REb'],
      ['Re', 'RE'],
      ['Re#', 'RE#', 'Mib', 'MIb'],
      ['Mi', 'MI'],
      ['Fa', 'FA', 'Mi#', 'MI#'],
      ['Fa#', 'FA#', 'Solb', 'SOLb'],
      ['Sol', 'SOL'],
      ['Sol#', 'SOL#', 'Lab', 'LAb'],
      ['La', 'LA'],
      ['Sib', 'SIb', 'La#', 'LA#'],
      ['Si', 'SI', 'Dob', 'DOb'],
    ],
  };

  static const Map<ChordsNotation, List<List<String>>> validMinorChordNames = {
    ChordsNotation.german: [
      ['c'],
      ['c#', 'db', 'des', 'cis'],
      ['d'],
      ['d#', 'eb', 'es', 'dis'],
      ['e'],
      ['f', 'e#', 'eis'],
      ['f#', 'gb', 'ges', 'fis'],
      ['g'],
      ['g#', 'ab', 'as', 'gis'],
      ['a'],
      ['b', 'a#', 'ais'],
      ['h', 'cb', 'ces'],
    ],
    ChordsNotation.germanIs: [
      ['c'],
      ['cis', 'db', 'des', 'c#'],
      ['d'],
      ['dis', 'eb', 'es', 'd#'],
      ['e'],
      ['f', 'e#', 'eis'],
      ['fis', 'gb', 'ges', 'f#'],
      ['g'],
      ['gis', 'ab', 'as', 'g#'],
      ['a'],
      ['b', 'a#', 'ais'],
      ['h', 'cb', 'ces'],
    ],
    ChordsNotation.english: [
      ['Cm'],
      ['C#m', 'Dbm'],
      ['Dm'],
      ['D#m', 'Ebm'],
      ['Em'],
      ['Fm', 'E#m'],
      ['F#m', 'Gbm'],
      ['Gm'],
      ['G#m', 'Abm'],
      ['Am'],
      ['Bbm', 'A#m'],
      ['Bm', 'Cbm'],
    ],
    ChordsNotation.dutch: [
      ['Cm'],
      ['Cism', 'Desm', 'C#m', 'Dbm'],
      ['Dm'],
      ['Dism', 'Esm', 'D#m', 'Ebm'],
      ['Em'],
      ['Fm', 'Eism', 'E#m'],
      ['Fism', 'Gesm', 'F#m', 'Gbm'],
      ['Gm'],
      ['Gism', 'Asm', 'G#m', 'Abm'],
      ['Am'],
      ['Besm', 'Aism', 'Bbm', 'A#m'],
      ['Bm', 'Cesm', 'Cbm'],
    ],
    ChordsNotation.japanese: [
      ['Ham'],
      ['Ei-ham', 'Hen-nim'],
      ['Nim'],
      ['Ei-nim', 'Hen-hom'],
      ['Hom'],
      ['Hem', 'Ei-hom'],
      ['Ei-hem', 'Hen-tom'],
      ['Tom'],
      ['Ei-tom', 'Hen-im'],
      ['Im'],
      ['Hen-rom', 'Ei-im'],
      ['Rom', 'Hen-ham'],
    ],
    ChordsNotation.solfege: [
      ['Dom', 'DOm'],
      ['Do#m', 'DO#m', 'Rebm', 'REbm'],
      ['Rem', 'REm'],
      ['Re#m', 'RE#m', 'Mibm', 'MIbm'],
      ['Mim', 'MIm'],
      ['Fam', 'FAm', 'Mi#m', 'MI#m'],
      ['Fa#m', 'FA#m', 'Solbm', 'SOLbm'],
      ['Solm', 'SOLm'],
      ['Sol#m', 'SOL#m', 'Labm', 'LAbm'],
      ['Lam', 'LAm'],
      ['Sibm', 'SIbm', 'La#m', 'LA#m'],
      ['Sim', 'SIm', 'Dobm', 'DObm'],
    ],
  };

  static const Set<String> _germanSharps = {
    'C#', 'Cis', 'D#', 'Dis', 'E#', 'Eis', 'F#', 'Fis', 'G#', 'Gis', 'A#', 'Ais',
    'c#', 'cis', 'd#', 'dis', 'e#', 'eis', 'f#', 'fis', 'g#', 'gis', 'a#', 'ais',
  };

  static const Set<String> _germanFlats = {
    'Db', 'Des', 'Eb', 'Es', 'Gb', 'Ges', 'Ab', 'As', 'B', 'Cb', 'Ces',
    'db', 'des', 'eb', 'es', 'gb', 'ges', 'ab', 'as', 'b', 'cb', 'ces',
  };

  static const Map<ChordsNotation, Set<String>> sharpNotes = {
    ChordsNotation.german: _germanSharps,
    ChordsNotation.germanIs: _germanSharps,
    ChordsNotation.english: {
      'C#', 'D#', 'E#', 'F#', 'G#', 'A#',
      'C#m', 'D#m', 'E#m', 'F#m', 'G#m', 'A#m',
    },
    ChordsNotation.dutch: {
      'C#', 'Cis', 'D#', 'Dis', 'E#', 'Eis', 'F#', 'Fis', 'G#', 'Gis', 'A#', 'Ais',
      'C#m', 'Cism', 'D#m', 'Dism', 'E#m', 'Eism', 'F#m', 'Fism', 'G#m', 'Gism', 'A#m', 'Aism',
    },
    ChordsNotation.japanese: {
      'Ei-ha', 'Ei-ni', 'Ei-ho', 'Ei-he', 'Ei-to', 'Ei-i',
      'Ei-ham', 'Ei-nim', 'Ei-hom', 'Ei-hem', 'Ei-tom', 'Ei-im',
    },
    ChordsNotation.solfege: {
      'Do#', 'DO#', 'Re#', 'RE#', 'Mi#', 'MI#', 'Fa#', 'FA#', 'Sol#', 'SOL#', 'La#', 'LA#',
      'Do#m', 'DO#m', 'Re#m', 'RE#m', 'Mi#m', 'MI#m', 'Fa#m', 'FA#m', 'Sol#m', 'SOL#m', 'La#m', 'LA#m',
    },
  };

  static const Map<ChordsNotation, Set<String>> flatNotes = {
    ChordsNotation.german: _germanFlats,
    ChordsNotation.germanIs: _germanFlats,
    ChordsNotation.english: {
      'Db', 'Eb', 'Gb', 'Ab', 'Bb', 'Cb',
      'Dbm', 'Ebm', 'Gbm', 'Abm', 'Bbm', 'Cbm',
    },
    ChordsNotation.dutch: {
      'Db', 'Des', 'Eb', 'Es', 'Gb', 'Ges', 'Ab', 'As', 'Bb', 'Bes', 'Cb', 'Ces',
      'Dbm', 'Desm', 'Ebm', 'Esm', 'Gbm', 'Gesm', 'Abm', 'Asm', 'Bbm', 'Besm', 'Cbm', 'Cesm',
    },
    ChordsNotation.japanese: {
      'Hen-ni', 'Hen-ho', 'Hen-to', 'Hen-i', 'Hen-ro', 'Hen-ha',
      'Hen-nim', 'Hen-hom', 'Hen-tom', 'Hen-im', 'Hen-rom', 'Hen-ham',
    },
    ChordsNotation.solfege: {
      'Reb', 'REb', 'Mib', 'MIb', 'Solb', 'SOLb', 'Lab', 'LAb', 'Sib', 'SIb', 'Dob', 'DOb',
      'Rebm', 'REbm', 'Mibm', 'MIbm', 'Solbm', 'SOLbm', 'Labm', 'LAbm', 'Sibm', 'SIbm', 'Dobm', 'DObm',
    },
  };

  static const Set<String> _germanCommonFalseFriends = {
    'Cm', 'Dm', 'Em', 'Fm', 'Gm', 'Am', 'Bm',
    'co', 'c#o', 'dbo', 'deso', 'ciso', 'do', 'd#o', 'ebo', 'eso', 'diso',
    'eo', 'fo', 'f#o', 'gbo', 'geso', 'fiso', 'go', 'g#o', 'abo', 'aso',
    'giso', 'ao', 'bo', 'a#o', 'aiso', 'ho',
    'cb', 'c#b', 'dbb', 'desb', 'cisb', 'd#b', 'ebb', 'esb', 'disb', 'fb',
    'f#b', 'gbb', 'gesb', 'fisb', 'g#b', 'abb', 'asb', 'gisb', 'bb', 'a#b',
    'aisb', 'hb',
    'cm', 'c#m', 'dbm', 'desm', 'cism', 'dm', 'd#m', 'ebm', 'esm', 'dism',
    'em', 'fm', 'f#m', 'gbm', 'gesm', 'fism', 'gm', 'g#m', 'abm', 'asm',
    'gism', 'am', 'bm', 'a#m', 'aism', 'hm',
  };

  static const Map<ChordsNotation, Set<String>> falseFriends = {
    ChordsNotation.english: {},
    ChordsNotation.german: {
      ..._germanCommonFalseFriends,
      'C#m', 'D#m', 'F#m', 'G#m',
    },
    ChordsNotation.germanIs: _germanCommonFalseFriends,
    ChordsNotation.dutch: {},
    ChordsNotation.japanese: {},
    ChordsNotation.solfege: {},
  };

  static String formatNoteName(
    ChordsNotation notation,
    Note note, {
    required bool minor,
  }) {
    switch (notation) {
      case ChordsNotation.german:
        final base = switch (note) {
          Note.c => 'C',
          Note.cSharp => 'C#',
          Note.dFlat => 'Db',
          Note.d => 'D',
          Note.dSharp => 'D#',
          Note.eFlat => 'Eb',
          Note.e => 'E',
          Note.eSharp => 'E#',
          Note.f => 'F',
          Note.fSharp => 'F#',
          Note.gFlat => 'Gb',
          Note.g => 'G',
          Note.gSharp => 'G#',
          Note.aFlat => 'Ab',
          Note.a => 'A',
          Note.aSharp => 'A#',
          Note.bFlat => 'B',
          Note.b => 'H',
          Note.cFlat => 'Cb',
        };
        return minor ? base.toLowerCase() : base;
      case ChordsNotation.germanIs:
        final base = switch (note) {
          Note.c => 'C',
          Note.cSharp => 'Cis',
          Note.dFlat => 'Des',
          Note.d => 'D',
          Note.dSharp => 'Dis',
          Note.eFlat => 'Es',
          Note.e => 'E',
          Note.eSharp => 'Eis',
          Note.f => 'F',
          Note.fSharp => 'Fis',
          Note.gFlat => 'Ges',
          Note.g => 'G',
          Note.gSharp => 'Gis',
          Note.aFlat => 'As',
          Note.a => 'A',
          Note.aSharp => 'Ais',
          Note.bFlat => 'B',
          Note.b => 'H',
          Note.cFlat => 'Ces',
        };
        return minor ? base.toLowerCase() : base;
      case ChordsNotation.english:
        final base = switch (note) {
          Note.c => 'C',
          Note.cSharp => 'C#',
          Note.dFlat => 'Db',
          Note.d => 'D',
          Note.dSharp => 'D#',
          Note.eFlat => 'Eb',
          Note.e => 'E',
          Note.eSharp => 'E#',
          Note.f => 'F',
          Note.fSharp => 'F#',
          Note.gFlat => 'Gb',
          Note.g => 'G',
          Note.gSharp => 'G#',
          Note.aFlat => 'Ab',
          Note.a => 'A',
          Note.aSharp => 'A#',
          Note.bFlat => 'Bb',
          Note.b => 'B',
          Note.cFlat => 'Cb',
        };
        return minor ? '${base}m' : base;
      case ChordsNotation.dutch:
        final base = switch (note) {
          Note.c => 'C',
          Note.cSharp => 'Cis',
          Note.dFlat => 'Des',
          Note.d => 'D',
          Note.dSharp => 'Dis',
          Note.eFlat => 'Es',
          Note.e => 'E',
          Note.eSharp => 'Eis',
          Note.f => 'F',
          Note.fSharp => 'Fis',
          Note.gFlat => 'Ges',
          Note.g => 'G',
          Note.gSharp => 'Gis',
          Note.aFlat => 'As',
          Note.a => 'A',
          Note.aSharp => 'Ais',
          Note.bFlat => 'Bes',
          Note.b => 'B',
          Note.cFlat => 'Ces',
        };
        return minor ? '${base}m' : base;
      case ChordsNotation.japanese:
        final base = switch (note) {
          Note.c => 'Ha',
          Note.cSharp => 'Ei-ha',
          Note.dFlat => 'Hen-ni',
          Note.d => 'Ni',
          Note.dSharp => 'Ei-ni',
          Note.eFlat => 'Hen-ho',
          Note.e => 'Ho',
          Note.eSharp => 'Ei-ho',
          Note.f => 'He',
          Note.fSharp => 'Ei-he',
          Note.gFlat => 'Hen-to',
          Note.g => 'To',
          Note.gSharp => 'Ei-to',
          Note.aFlat => 'Hen-i',
          Note.a => 'I',
          Note.aSharp => 'Ei-i',
          Note.bFlat => 'Hen-ro',
          Note.b => 'Ro',
          Note.cFlat => 'Hen-ha',
        };
        return minor ? '${base}m' : base;
      case ChordsNotation.solfege:
        final base = switch (note) {
          Note.c => 'Do',
          Note.cSharp => 'Do#',
          Note.dFlat => 'Reb',
          Note.d => 'Re',
          Note.dSharp => 'Re#',
          Note.eFlat => 'Mib',
          Note.e => 'Mi',
          Note.eSharp => 'Mi#',
          Note.f => 'Fa',
          Note.fSharp => 'Fa#',
          Note.gFlat => 'Solb',
          Note.g => 'Sol',
          Note.gSharp => 'Sol#',
          Note.aFlat => 'Lab',
          Note.a => 'La',
          Note.aSharp => 'La#',
          Note.bFlat => 'Sib',
          Note.b => 'Si',
          Note.cFlat => 'Dob',
        };
        return minor ? '${base}m' : base;
    }
  }

  /// Formats a [MajorKey] as a major / relative-minor pair in [notation]
  /// (for example `"C / Am"` in English or `"C / a"` in German).
  static String formatMajorKeyPair(
    ChordsNotation notation,
    MajorKey key, {
    bool forceSharps = false,
  }) {
    final majorNote = forceSharps
        ? convertToSharp(key.baseMajorNote, notation)
        : key.baseMajorNote;
    final minorNote = forceSharps
        ? convertToSharp(key.baseMinorNote, notation)
        : key.baseMinorNote;
    final majorName = formatNoteName(notation, majorNote, minor: false);
    final minorName = formatNoteName(notation, minorNote, minor: true);
    return '$majorName / $minorName';
  }
}
