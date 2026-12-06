-- =====================================================================
-- lang/de.lua  --  German texts of Wingman in the Flight Bag tool
-- =====================================================================
-- SD card path: /SCRIPTS/WINGMAN/lang/de.lua
-- Same areas and ids as lang/en.lua; a text missing here is shown in
-- English. {name} is a placeholder. Plain quotes and dots only: the
-- radio's font has no typographic ones.
-- =====================================================================
-- SPDX-License-Identifier: GPL-2.0-only
-- Copyright (C) 2026 Mariator-pro
-- =====================================================================

return {
  fields = {
    mascot     = { label = "Maskottchen", hint = "Figur oder Modellbild auf der Warteseite",
                   choices = { model = "Modellbild" } },
    flightTime = { label = "Flugzeit", hint = "Zeit neben dem Akku-% im Flug",
                   choices = { timer = "EdgeTX-Timer 1", timeleft = "Restzeit-Timer" } },
    gpsView    = { label = "Seitenstil", hint = 'Flug-Seite: Kompass, Horizont ("Telem Ratio" ab 1:4) oder Kacheln',
                   choices = { compass = "Kompass", horizon = "Horizont", tiles = "Kacheln" } },
    barStyle   = { label = "Balkenstil", hint = "Balken für Akku und Verbindung: durchgehend, in Blöcken oder in Zonen",
                   choices = { solid = "Durchgehend", segments = "Segmente", zones = "Zonen" } },
    switchPage = { label = "Schalterseite", hint = "Schalter und FC-Modi auf der Warteseite (Querruder rechts)" },
    channelPage = { label = "Kanalseite", hint = "Kanalausgaben im Menü der Warteseite" },
    packSuggest = { label = "Akku-Empfehlung", hint = "Empfohlener Akku und Akkuliste auf der Warteseite" },
    language   = { label = "Sprache", hint = "Sprache von Flight Bag" },
  },
  resets = {
    settings = { label = "Einstellungen zurücksetzen",
                 ask = "Einstellungen von Wingman zurücksetzen? \"In Wingman zeigen\" und FC-Modi bleiben.",
                 desc = "Maskottchen, Seitenstil und Balkenstil (für alle Modelle) Schalterseite, Kanalseite und Akku-Empfehlung bekommen wieder ihre Vorgaben. \"In Wingman zeigen\" aller Modelle (mit eigenem Seiten- und Balkenstil) und die gespeicherten FC-Modi bleiben. Flugzeit und Sprache bleiben, sie gelten für alle Apps." },
    factory  = { label = "Alles löschen",
                 ask = "Alles in Wingman löschen? \"In Wingman zeigen\" und FC-Modi werden gelöscht, die Einstellungen zurückgesetzt.",
                 desc = "Jedes Modell zeigt wieder Akku, Verbindung und GPS, die gespeicherten FC-Modi werden gelöscht und die Einstellungen bekommen ihre Vorgaben. Flugzeit und Sprache bleiben, sie gelten für alle Apps." },
  },
  setup = {
    coreMissing = "Core von {app} fehlt",
    coreOld     = "Core von {app} zu alt",
    coreNew     = "Core von {app} zu neu",
  },
  files = { core = "Core", config = "Einstellungen", widget = "Widget" },
}
