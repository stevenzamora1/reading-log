# Changelog

## 1.6.0

### Your reading, away from KOReader too

- **Log a session** (#15): reading done on paper, in an audiobook or in another
  app. The day, when you started, the time read and the pages read (or just
  the page you reached). It counts on every card: the day's time and pages,
  the cover calendar, goals, streaks, the months and years and the Year in
  review. It's kept in Reading Log's own settings; KOReader's statistics
  file is never written.
- **Picking the book**: up to eight of your most recent books as covers,
  then **Not on the device** (a new book, straight on to its session) and
  **Search the device** (part of a title, author or file name, or browse
  the folders).
- **The session form is a card**: the book's cover and title, the day (‹ ›
  or a date picker), **Started at** (showing when it ends), the time read
  (− +, quick choices from 15 m to 2 h, or a picker), the pages read and the
  page you reached.
- **Add a book** read on paper or in another app, all on one form: a cover
  picture of your own, title, author, pages, genre (counted in the year's
  genres), description, status (Reading or Finished), the days you started
  and finished it, and its sessions. Two checkboxes: a 1-minute, 1-page
  session on its start and finish days (so the cover calendar shows it on
  them), and **Also put it on my shelves**, which writes a small EPUB of it
  (title, author, description, genres, cover) to a Reading Log books folder,
  so Bookshelf and the file browser show it, with its progress and status
  kept up to date. **Edit book** opens the same form.
- **New module: Log reading**: + Session and + Book in a tap, with what
  you've logged today or your last session (tap it to change it).
- **Log a session from the cover calendar**: tap any day, an empty one too
  (not one still to come); its card has **+ Log a session**, the form starts
  on that day, and you're back on the day after saving.
- All of it is in **Tools > Reading Log > Your reading**; no module needed.

### Books you've read (was Your books)

- **A page of its own**: a grid of covers, with Sort, Year, **Show** (all
  books, on this device, added by hand, or no longer on the device) and
  + Add a book; swipe or ‹ › for more.
- **A book's page is full screen**: its cover (with Open book, or Edit book
  for one added by hand), its time read and the years, status, Started and
  Finished, genres and collections; Hide from stats, Hide from yearly recap
  and Delete stats (or Remove book); + Log a session; and every session with
  it, a page at a time.
- **Started and Finished fill themselves in** for a book read on the
  device: the first day you read it and the day it counted as finished,
  marked "from your reading". Set one yourself to change it.
- A book whose file is gone is tagged **Not on device** (was "deleted").

### Past reading sessions

- **A page of its own**: every sitting, KOReader's and the ones you logged,
  back to your very first, each with its book's cover, under each day's
  heading with the day's time and pages; most recent first or longest
  first. **Go to a day** jumps straight to one.
- **Change or delete any session**, KOReader's own sittings too: tap it
  here or on a book's page (Change, Delete, Go to the book). For KOReader's
  sittings, Reading Log keeps your version and leaves the original out of
  its stats (KOReader's file isn't written); **Undo my change** brings it
  back.
- **Overlapping sessions**: saving one that overlaps another says so, since
  the overlap would be counted twice. Sessions of the same book can be
  **combined into one**: from the first start to the last end, each minute
  counted once, the pages added up (Undo splits them again).

### Cards

- **Cover calendar: the whole year, in the card.** A Year button turns the
  card into the year: its pages, books and time along the top, then a row a
  month with the covers of the books finished in it, ‹ › through the years.
  Tap a month for its books as cards. The card's settings can open it on
  the year.
- **Reading trends: tap a trend** for a chart of its year week by week
  (books finished: month by month) with the last 90 days' average and the
  year's, what it means, and arrows through the others. Without 90 days
  yet, the chart of what there is, with a note.
- **A month's books as cards** (TBR year, Book club's whole year): the
  cover, title, author, status, how far you are (or when you finished it)
  and its pages. Buttons: Status, Remove (takes it out of the month) and
  Choose books.
- **Choosing a month's books shows the covers** (TBR year, Book club's
  whole year): a full page of them, a month at a time (‹ ›). Tap a cover to
  put it in the month or take it out; a chosen one is framed and ticked. On
  the TBR year, each book has its month under it; on the Book club, a book
  picked for another month says which. Swipe for more covers.
- **TBR year: finished books stay in their month**, ticked, even after
  leaving the collection; choosing a month's books shows them too, and the
  same goes for a Book club's picks. Books with no month come first.
- **Show all**: a card of books you go through one at a time (a year's
  goal, a month, a day of the cover calendar) has **Show all N books** at
  the top: their covers as a grid, a page at a time. Tap one to go back to
  it, one at a time.

### Menus and screens

- **Tools > Reading Log, tidied**: **Your reading** (Log a session, Add a
  book, Books you've read, Past reading sessions, Count each book once, when
  a book counts as finished), **Streaks and weeks** (Streak grace, Week
  starts on) and **Screens and modules** (Full refresh on page change,
  Bookshelf progress bars in my style, Duplicate modules).
- **Full refresh on page change** (#14): a full refresh when the Dashboard
  changes page, every page or every 2 or 3, to clear the traces colour
  screens leave behind. Off as it comes.
- **Screenshots work over Reading Log's own screens** (the forms, the full
  pages, a day of the cover calendar): two fingers on opposite corners, or a
  swipe from corner to corner.
- **No more "…"** after the names of buttons and menu items.
- **Choosing a file takes a tap** (a cover picture, a Control centre
  picture, a book from Browse folders); a long-press still works.

### Year goals, year by year

- **Each year keeps its own goal.** This year's is still Simple UI's or
  Bookshelf's; Reading Log remembers it for the year, so changing it no
  longer changes the years before. The Year goal card's settings have one
  row, **Goals for past years**: a year at a time (‹ 2026: 40 books ›),
  back as far as the Yearly page goes; tap the year to change its goal.
- **The Year goal card follows the Yearly page**: step back a year and it
  shows that year's books against that year's goal ("Goal reached" or
  "N books short"), or "No goal set for that year". So does the Dashboard's
  small goal, and the Year in review shows each year's own goal.
- **Tap the Year goal card** for that year's books as cards, newest first,
  with the day each was finished (only its collection's, for a collection
  goal), or all of them at once with Show all. Its tap setting now says so
  (it said "nothing").
- **Finish speed follows the Yearly page** too.

### Fixed

- In the Year in review, tapping the Longest sitting tile did nothing (and
  logged an error).
- A day's card on the cover calendar gives its memory back when it closes.

## 1.5.3

- **Bookshelf progress bars in your style.** Tools > Reading Log > Bookshelf
  progress bars in my style: the %bar in Bookshelf's home-screen lines is
  drawn in the style your cards use, in your accent colours: a rounded bar
  (Default), hearts (Cute), lit segments (Cyber), a brass ledger rule with a
  diamond (Dark Academia), and for the downloaded styles silk and a spider
  (Gothic), paw prints (Dachshund), pines (Forest), a wave and a fish
  (Ocean), stars to a planet (Space), dripping honey (Honey), a string of
  lights (Christmas) and snowflakes (Winter). A mix of your own follows its
  rings. One line can use it on its own too: set its bar style to "Reading
  Log". Off by default. Raise the bar's height (around 200%) so the pictures
  have room; thin, vertical and reversed bars stay Bookshelf's.
  On a dark shelf, an accent too dark to see is made lighter in its own
  colour rather than washed out to grey.
  They keep their colours on every shelf, wallpaper or not.
- **Night mode: White cards go dark, or other colours at night** (issue #13).
  With the White colours, the cards now turn over with the screen in night
  mode, like the rest of KOReader; other colours keep their look. Styles and
  colours > **In night mode** sets it: Automatic (that), Turn over with the
  screen, Same as by day, or White, Dark or Paper (or the style's own) for
  the night, shown as they are: White by day and Dark at night, say, or
  any other style's colours (Cyber colours, Christmas colours). The
  cards change over when night mode does. Covers keep their real colours.
- **Styles and colours, tidier.** Style, Colours and In night mode are one
  row each, like Font ("Style: Christmas"): tap to choose from the list.
  Lists that end in Back no longer have a Close button too.
- **Your mix.** Choosing a style sets every card's look, so looks picked card
  by card (a chess board, book spines, hearts) were lost each time. They're
  now kept, and Style > **Your mix** puts them back.
- **Font list:** each font's name is shown in that font.
- **Duplicate modules** (issue #10). Tools > Reading Log > Duplicate modules:
  have more than one of a card, each with settings of its own.
  - **Book club**: 1 to 4 (1 as it comes). Book club 2 has its own
    collection, book of the month, title and look, so two clubs can sit on
    the Dashboard side by side.
  - **Decades**: 1 to 4 (1 as it comes), one collection each.
  - **Quote of the day**: 1 to 4 (4 as it comes, as before). Lower it to
    take the quote copies you don't use out of the lists.
  The copies show up in the card lists of the Dashboard, Simple UI and
  Bookshelf right after their first. KOReader asks to restart when a count
  changes.
- **Year in review** (new card, and a new Dashboard page, **Recap**): your
  year page by page, turned with the arrows and dots at the bottom.
  - **Overview:** books, hours, pages and reading days; hours each month
    with the best and slowest picked out; tiles for best and slowest month,
    longest streak, biggest day, when you read most (early bird to night
    owl), longest sitting, top author, the book you spent most time with,
    quickest and slowest reads, first and latest book, highlights.
  - **Every book finished**, cover to cover. Tap a cover (or a spine on
    the shelf) for its card, as on the cover calendar: the time and pages
    you read it this year, when you finished it and how long it took. Its
    buttons: **Hide from the recap** (out of its lists; its time stays in
    the totals) and **Delete its statistics** (asks first; removes its time
    and pages from every card, like KOReader's Reset statistics per book).
    Hidden books are listed in the card's settings, a tap shows one again.
  - **Your year on a shelf:** every book a spine, as thick as its pages and
    coloured by genre; longest, shortest and average. Books with no genre
    take your style's colours.
  - **Where your time went:** a map of your genres, each block as big as
    its share of your time (hours and %), and the one that grew over the
    year ("a rising interest in ...").
  - **Your people:** your top author, and your top five as piles of their
    books, each as thick as the time spent in it.
  - **On repeat:** the series you binged, its covers, how many books, how
    many hours and how fast.
  - **Where you lived:** the five books you spent most time in.
  - **Your highlights:** a podium of your three most-highlighted books,
    and a line from the most-highlighted one, framed.
  - **Your pace:** a race, each book in its own lane as far along as its
    pages an hour; your typical sitting, with every sitting by length.
  - **When you read:** your day hour by hour (morning, afternoon, evening,
    night), how your reading splits between them, the days of the week,
    and every day of the year.
  - **Milestones:** the year as a timeline (first book, 10th book, 1,000
    pages, 100 hours, the streak, the biggest day, the goal).
  - **This year vs last year:** the books as two piles, then the figures
    with the change;
    a year still going is compared with last year by the same date.
  It works on the Dashboard, in Simple UI, in Bookshelf and on ZenOS's
  Home (9/10 of it to start with; Size in its settings). It gathers
  nothing until you tap its Start button (once a session), then shows
  "Gathering your year…" for the few seconds it takes. Genres and series
  come from your books' metadata (in Bookshelf, from the books in your
  reading history). The page buttons at the bottom are big, in your style.
  It takes its colours and corners from your style, and each style's own
  look: in **Cute** the genres float as hearts, the charts are little books
  with a heart on the best, the milestones and the page you're on are
  hearts; in **Dark Academia** the genres are wax seals and the charts are
  candles; in **Cyber** the genres are neon panels with cut corners,
  scanlines and a meter, the tiles, podium and quote are neon panels, the
  charts are segments and the milestones diamonds. The downloaded styles have their own things too: the genres
  float as Christmas baubles, dachshund paw prints, forest leaves, gothic
  roses, honeycomb cells, ocean bubbles or space planets (in Winter, your top three
  genres build a snowman, biggest at the bottom), which also mark the milestones and the page you're on; and a
  style's own chart bars (presents, trees, stars) show on its charts. (A
  style can bring its own with recapMark in its draw.lua.)
  Arrows at the top go back ten years (read straight from the statistics,
  so older years work too). Pages with nothing to show are left out.
- **Book club: this year's books.** With books chosen for this year's
  months, the card's "x of N read" counts those, not the whole collection
  (one collection can hold this year's and next year's books).
- **Bigger covers in the year views** (TBR year, Book club's whole year):
  less padding, a slimmer month name, and as many months across as gives
  the biggest covers for the card's shape; a busy month fans its covers
  out at full size.
- **New module: TBR year.** Plan the books you want to read month by
  month, this year or next: a tile for every month with its books, ticked
  when read, and the year's tally. Pick its collection in its settings and
  tap a month to choose its books (a book already planned for another month
  says which). Opens on: This year or Next year. Dashboard, Simple UI,
  Bookshelf and ZenOS.
- **Book club: the whole year.** Book club settings > Show > The whole
  year: a tile for each month with its picks, ticked when read, this month
  framed, the year's tally, and arrows for earlier years and next year
  (and later ones you've already chosen books for). Tap a month for
  its books, or to choose them. Each copy (Book club 2 and on) can show its
  own view, and now keeps its own look too (Data stream and Ledger only
  ever applied to the first).
- **Streak grace.** Tools > Reading Log > Your reading > Streak grace (also
  in the Streak flame's and Activity rings' settings): how many days in a
  row you can skip before your streak breaks. Off (as it comes), 1, 2 or 3
  days. The streak counts the days you read; skipped days don't add to it.
  Every streak follows it: the cards, the reader panel and the Year in
  review's longest streak.
- **Card lists A to Z.** Card settings, and the list for picking a row's
  card, are sorted by name instead of page order.
- **Your books** (was Change a book's dates). Tools > Reading Log > Your
  reading > Your books: every book you've read (deleted ones too, from
  KOReader's statistics) and the books you add by hand, A to Z or most
  recent first, all years or one. A book's page: its status (Unopened,
  Reading, On hold, Finished), its start and finish
  dates (a deleted book's too), Hide from your stats (left out of the
  books read, the covers, the lists and the Year in review; its reading
  time stays in the days it was read), Hide from the yearly recap only,
  and Delete its statistics. **Add a book** read on paper or another
  reader (title, author, pages): it counts as read in the month of its
  finish date, as a plain cover with its title.
- **A book's status from its card** (issue #7). A book's card (a day of
  the Cover calendar, a book of the Year in review) has a **Status** button:
  Reading, On hold or Finished, set as KOReader's book menu does. Every card
  follows at once. With "What counts as finished: Marked finished" (as it
  comes), Reading Log counts the same books as Simple UI.
- **Deleted books still count as finished.** KOReader's statistics keep every
  book you've read, deleted or not, so a month's pages stayed but its books
  read dropped to 0 once the files were gone. Now a finished book whose file
  is gone still counts, in the month it was finished, with its title and
  author (its cover shows as a plain card with the title):
  - Reading Log keeps a log of every book it has counted as finished
    (`finished_log` in its settings), so a book marked finished and then
    deleted keeps its place.
  - Books deleted before this update: the statistics show which ones were
    read to the end, and those count.
  - Tapping one says the file is no longer on the device.
  - To take a deleted book out for good, reset its statistics (Reading
    statistics > Reset statistics > Reset statistics per book): a finished
    book whose file is gone counts only while the statistics still have it.
- **Control centre: SVG icons and KOReader's icons.** A button's picture can
  now be an SVG as well as a PNG or JPEG, and **KOReader's icons…** offers
  every icon in `koreader/icons` (where icon packs such as Solar put theirs)
  and KOReader's own, as the reader panel's buttons already could.

## 1.5.2

- **Starts quicker.** Reading Log keeps its parts compiled in KOReader's
  cache folder (`koreader/cache/readinglog`, under 1 MB), so after the
  first start it no longer reads a megabyte of Lua each time KOReader
  opens: about 25 times quicker to load (roughly a third of a second less
  on an e-reader). They're made again after an update; errors still name
  the file and line.
- **Any font for the cards.** Styles and colours > Font lists every font on
  your reader, as well as the style's own and your UI font. A font's bold
  is its family's bold when it has one.
- Fixed: a style set in a serif (Dark Academia, Forest, Gothic, Ocean,
  Space) lost its font when put on White, Dark or Paper. The font goes with
  the style now, whatever its colours.
- Fixed: on ZenOS, a tapped Dashboard tab could flash and then do nothing.
  ZenOS sometimes builds its Home again between a tap and the redraw after
  it, and the redraw went to the card that had just been replaced. It now
  goes to the one on screen. The tab's flash no longer redraws everything
  waiting (which could set off that rebuild).

## 1.5.1

- **A tapped day of the calendar** (the Calendar page, Week in covers) opens
  a card of its own: the date, and a book read that day with its cover,
  title, author and status (Reading, Finished, On hold), the time read, the
  pages, and how far through the book the day got. With more than one book,
  the arrows (or a swipe left or right) go through them. Tap the book to
  open it; tap outside the card, the X or Back to close it. A downloaded
  style dresses the cover as on Continue reading. It opens, turns and closes
  with a flashing refresh, so it leaves no ghost on the calendar.
- **Black and white.** Styles and colours > **Screen**: Automatic (the
  default: black and white on a greyscale reader), Colour, or Black and
  white. In black and white the accent pickers offer four shades instead of
  colours: Black, Dark grey, Grey and Light grey (on dark cards they go from
  white to a dark grey). A colour picked before gives way to Black and Grey.
  The shades are in the list on colour screens too.
- **Font.** With a style set in a serif (Dark Academia, Gothic, Forest,
  Ocean, Space), Styles and colours > **Font** keeps it, or uses your UI
  font instead.
- **Count each book once** (Tools > Reading Log > Your reading, and the
  settings of the cards that count finished books; on unless turned off).
  KOReader's statistics can hold the same book twice, when its file changed
  (Calibre rewrote its metadata, a new download, a converted copy,
  statistics synced from another reader), and with "What counts as
  finished" on Read to the end or Either both copies counted, doubling the
  Year goal and Year in covers. With this on, a book with the same title and
  author counts once, at its latest read-through; so does a book with two
  copies of its file.
- **Choose which books the quotes come from.** A quote card's settings >
  This card quotes from has **Include** and **Exclude**, each a list of your
  collections and of the books with highlights to tick. Include ticks quote
  only from those books (nothing ticked: every book); Exclude ticks are never
  quoted, even when included. Each quote card has its own (Quote of the day
  from your favourites, the second one from everything else, say), and the
  cards still never show the same highlight at once. Books added to a ticked
  collection later count straight away; a deleted collection is just
  ignored.
- **A tapped quote opens the book at that highlight** now unless you choose
  otherwise (Tapping a quote opens > The book, where you left off). Before,
  it opened where you left off unless you'd changed it.
- **Highlight colours for the quotes.** A quote card's settings >
  **Highlight colours** lists the colours your highlights use; untick one
  and its highlights stay off that quote card (say, the red ones you use
  for names or words to look up). Highlights made before KOReader had
  colours are always quoted.
- **Tidier card settings.**
  - Card colour is one button now, beside Styles and colours, instead of
    four buttons under a heading (on every card).
  - On Year goal, Year in covers, Recently finished and Finish speed, "A
    book counts as finished when" and "Count each book once" are behind one
    button, What counts as finished, which shows the choice.
  - Each card's own settings come first, then how it looks, then what a tap
    does (Quote of the day's look and the dot colours on Finish speed and
    Decades had been in among their own settings).
  - Styles and colours: the two accent colours share a row.
- Fixed: a setting's value cut short in a menu (Card colour: Звичайний, …)
  could break a letter in two in Ukrainian, Spanish, French and the other
  languages with accents. It's cut by letters now.
- Fixed: with Simple UI and Bookshelf both installed, the Dashboard's tabs
  and the Control centre's buttons could seem to do nothing, or catch up
  slowly a tap behind. Simple UI can keep its Home marked as hidden under a
  book after the book closed, and Reading Log didn't redraw a card on a
  hidden screen. Now it redraws whenever the Home is in front.
- **A quicker Dashboard on ZenOS and full screen** (and quicker pages on
  Simple UI and Bookshelf too).
  - Each page is kept as a finished picture once drawn, so turning back to
    it is a single copy onto the screen instead of every card drawn again.
    A page with a clock keeps its cards' pictures instead, so only the clock
    is drawn again. Up to six screens' worth are kept (about 12 MB on a
    greyscale reader, 51 MB on a Libra Colour); one not used for ten minutes
    is let go of.
  - All six pages are kept ready, and a page is drawn again only when
    something on it may have changed.
  - A few seconds after a page turn, the pages either side of it are drawn
    and painted ahead, one at a time while nothing else is going on, so the
    next tab is instant too.
  - A tab whose page still has to be drawn flashes dark the moment it's
    tapped, so you can see the tap was taken.
  - Without Simple UI (ZenOS, full screen), every piece of text looked for
    one of Simple UI's files on the disk, hundreds of times a page. A file
    that isn't there is now looked for at most once a minute.
  - Reading trends are worked out once a day (and again after reading), not
    on every page turn.
- Fixed: on ZenOS, a Dashboard tab could seem to do nothing, then switch
  seconds later (or a tap behind). ZenOS holds back its Home's redraws while
  its update check runs in the background, which it does after waking with
  Wi-Fi on and again and again while the check fails. The Dashboard now
  puts its page on screen straight away meanwhile.

## 1.5.0

- **A style's cards on your home screen's own background.** Styles with
  their own page colour (Cyber, Dark Academia, Gothic, Christmas...) can
  leave Simple UI's, Bookshelf's or ZenOS's background behind the
  Dashboard's cards: Styles and colours > Behind the Dashboard's cards >
  Your home screen's. Full screen keeps the style's colour.
- **Colours instead of Theme.** A style decides how things are drawn, the
  colours what they're drawn in. Styles and colours now has the Style
  first, then **Colours**: the style's own (when it brings some: Cyber,
  Dark Academia, the downloaded ones), or White, Dark or Paper. Gothic's
  roses on White, say, are still Gothic.
- **Styles can draw the Dashboard's tabs.** Downloaded styles get a tab bar
  of their own: Gothic an iron fence with the open tab under an arch,
  Christmas a garland and a ribbon, Forest a branch and a wooden sign,
  Ocean a wave and a lifebuoy, Space stars and a planet, Honey honeycomb
  and a bee, Winter icicles and a frosted pane.
- **A shorter long-press menu on the Dashboard:** Dashboard pages
  (was Pages and cards), Styles and colours, Card settings, and Reset to
  default (was Put the whole Dashboard back as it came). The style buttons
  that sat in it are in Styles and colours. "Put this page / button back as
  it came" are now "Reset this page / button to default", and + Add a page
  sits under the page buttons. Dashboard margin is only in Tools > Reading
  Log > Styles and colours now.
- **When tapped: any KOReader action.** On ZenOS, Simple UI and full
  screen, a card's When tapped setting now offers **Any KOReader action…**:
  the same list as KOReader's gestures (night mode, the frontlight, Wi-Fi,
  a plugin, ...). Bookshelf already had its own action chooser.
- **Simpler menus.** Tools > Reading Log is down to five items: Open the
  dashboard, **Styles and colours…** (the style, its colours, Get more
  styles and Your styles, in one place), **Your reading** (what counts as
  finished, the day the week starts, a book's dates), **Reader panel**, and
  **About and updates** (updates, Diagnostics and About). Look and colours is
  now called Styles and colours; "Cards on their own" only shows when your
  style leaves the choice. The reader panel's parts are under What it shows,
  and only the buttons in use are listed, with How many as a number to pick.
  Every card's settings go in the same order: what it shows, then its look,
  then what a tap does.
  The Dashboard's margin moved from its long-press menu to Styles and
  colours.

- **Dots in your style's colours.** Decades and Finish speed now colour
  their dots from your style (its accents and chart colours, each book
  keeping its colour), so they stand apart and still fit. **Book covers**
  and **One colour** are still in the card's settings.
- **Faster with a long reading history.** The reading figures, reading
  sessions and pages turned are read in full once; after that only the days
  since (after a sitting, just today) are read from the statistics database,
  and what came before is kept in settings/readinglog_statscache.lua so a
  restart starts quick too. Nothing shown changes: it's read in full again
  whenever anything before then could have (a book's page count changing,
  older statistics synced in, a book's statistics deleted). On a library of
  450 books and 6 years of statistics the dashboard's first load went from
  about 2 s to 0.7 s on a computer (more on an e-reader), and reading after a
  sitting from 0.6 s to 0.04 s.
- **Lifetime pages** drops its bar to the next round number (Pages goal is
  the card for a goal now) and the "a day on average" line, so the total is
  bigger, and its This year, This month and This week rows
  can each be hidden in the card's settings; with all three hidden the total
  has the card to itself.
- **Thicker progress bars** on Continue reading and Book club, so a
  style's bar (the snail, the bee, ...) is easier to see in small cards.
- Fixed: on a short card or with a bigger text size, the fastest/slowest
  (or oldest/newest) books on Finish speed and Decades could spill out of
  the bottom of the card. They now fit, or step aside for the dots.
- Fixed: the week in the reader panel and the small Today strip drew plain
  rings for days to come instead of your style's own days.
- Fixed: Pages goal cut short its "pages a day to reach it" line on a
  narrow card; it gets a little smaller, or goes on two lines, instead.
- **Mini dashboard: cards stacked on the right.** With three cards or more
  and room for them, the first goes on the left and the others on top of
  each other on the right (This week over a goal, say); up to four cards
  now. "With three cards or more" in its settings: Auto, Side by side or
  Stacked on the right. Cards with a set shape, like This week, sit in the
  middle of a taller space instead of at its top.
- **The Dashboard's pages turn faster**, full screen and on ZenOS's Home:
  what the other pages need is worked out while you look at the first one,
  and on ZenOS a page turn is one screen update instead of two.
- **Cards on their own** says "Plain, like your home screen" instead of
  "Match Simple UI" (it applies to every home screen), and it's left out
  when the style always frames its cards (Cyber, Dark Academia and
  downloaded styles).
- Fixed: with a Reading Log widget at the top of ZenOS's Home, tapping the
  top of the screen opened the card instead of Zen's menu.
- Fixed: the Dashboard couldn't be switched on in ZenOS: it took the whole
  Home, and Zen always keeps one of its own widgets on. It starts at 9/10 now
  and can go to 10/10 once Zen's last widget is off.
- Fixed: on ZenOS, the widgets kept showing the figures from before you
  opened a book. Zen keeps its Home while you read and puts it back as it
  was; a Reading Log widget now notices that the statistics changed and
  draws itself again a moment later.
- Fixed: over a Simple UI wallpaper (Background opacity below Solid), with
  the Dashboard on your home screen's background, the plates behind the
  banner, the page titles, the month buttons and the tabs kept Simple UI's
  colours whatever the style. They take the style's card colours now.
- Fixed: the full-screen Dashboard opened from Simple UI with a wallpaper
  showing through (Background opacity below Solid) left its page unpainted,
  so the home screen showed behind it. Full screen always paints its page.
- Fixed: the Mini dashboard's Year goal, Monthly challenge and Continue
  reading tiles kept the plain ring and bar with a downloaded style; they
  use the style's drawings now, as the full cards do.
- Fixed: the Year goal followed the year the Yearly page was stepped back
  to; it always counts this year's books now.
- **Styles to download.** **Get more styles…** (in Tools > Reading Log >
  Styles and colours) lists
  the styles in [reading-log-styles](https://github.com/stevenzamora1/reading-log-styles): tap one to download
  it, update it or remove it. A downloaded style shows up in the Style list
  next to Default, Cute, Cyber and Dark Academia. A style can bring its own
  theme (card, page and frame colours, two accents), pick a look for every
  card, and draw the rings, the progress bars and the Monthly challenge its
  own way, dress the cover on Continue reading, and draw the Dashboard's
  tabs. Style files can draw and nothing else: they can't open files or
  use the network. If one fails, the usual drawing is used. How to make
  one: the README in reading-log-styles.
- **Your styles…** (in Styles and colours), without
  Wi-Fi: take Cute, Cyber or
  Dark Academia off the Style list (or put them back), and delete
  downloaded styles from the device. Get more styles lists the three
  built-in styles too.
- **Christmas**, the first style to download: cream cards in gold frames on
  a deep green page; a wreath and a candy cane for the rings, baubles for
  the days, a tree that gets an ornament for every book, stacks of presents
  for the bar charts, strings of lights for the lines and Today's timeline,
  wrapped presents on Reading trends, an advent calendar, candy-cane
  progress bars, and a present that opens to a book saying Merry Christmas
  for the Monthly challenge.
- **The Dashboard full screen, on its own.** Tools > Reading Log > Open the
  dashboard, or the new **Reading Log dashboard** gesture action, shows the
  Dashboard on a screen of its own, without Simple UI or Bookshelf. Swipe
  left or right to turn the page, swipe down to close it, long-press a card
  for its settings.
- **The Yearly page goes back through the years**
  ([#6](https://github.com/stevenzamora1/reading-log/issues/6)). The arrows
  at the top of the Yearly page step back up to ten years, like the Monthly
  page's months; Today comes back to this year. Time read, Longest reads,
  Books and pages and Year in covers all show the year picked.
- **Change a book's dates.** Tools > Reading Log > Your reading > Change a book's dates:
  pick a book from your reading history and set when you started and when
  you finished it, for when the statistics or your home screen have them
  wrong. Every card uses them (Finish speed, Year goal, the year and month
  lists, "days of reading"); a finish date also counts the book as finished
  on that day, and goes into the book's own settings when it is marked
  finished, so Simple UI shows the same date.
- **What counts as finished is up to you**
  ([#7](https://github.com/stevenzamora1/reading-log/issues/7)). Tools >
  Reading Log > A book counts as finished when (also in the settings of Year
  goal, Recently finished, Year in covers and Finish speed):
  - **Marked finished** (as before): the way your home screen counts
    finished books, on the day it was marked.
  - **Read to the end**: KOReader's reading statistics show you reached the
    last 1% of the book, marked finished or not, on the day you got there
    (like Reading Insights). A book read twice counts in the year of its
    latest read-through.
  - **Either**: one or the other, with the statistics' date when there is one.
- **A close button on the full-screen dashboard**: an X at the end of the
  tab bar.
- **Quotes can open at the highlight.** Every quote card's settings have
  "Tapping a quote opens": the book where you left off (as before), or the
  highlighted passage itself. The place you had reached stays on KOReader's
  back stack, so Back takes you there.
- **ZenOS widgets.** With [ZenOS](https://github.com/xZenLabs/zen-os) (or
  Zen UI), every card, the Mini dashboard and the Dashboard are widgets for
  its Home: Zen Settings > Home > Widgets. Long-press one for its settings,
  text size and height on the Home; swipe the Dashboard widget to turn its
  page. Books open through Zen.
- Reading Log no longer says it needs Simple UI or Bookshelf, and Look and
  colours and the styles are in Tools > Reading Log without them.
- **Pages goal**, a new card: pages read this year, this month or this
  week against a goal you set on the card, how far ahead or behind you
  are, and how many pages a day it takes to get there.
- **Finish speed**, a new card: a dot for each book you finished on a
  scale from a day to a year, in your style's colours, with the days a
  typical book takes, how many you finished in a week or less, and the
  fastest and slowest. This year or the last 12 months.
- **Decades**, a new card: when the books in your library were published.
  A dot for each book on a line of years, in your style's colours, with
  the typical year, the decade you have most books from, and the oldest
  and newest. Count every book or only finished ones, and pick a
  collection if you like. The years come from the book files themselves
  (EPUB, FB2, CBZ, MOBI and AZW3), read once in the background and kept;
  books with no date are counted separately. With Bookshelf 6.4 or newer,
  a publication date you set in Bookshelf is the one used, so the card
  agrees with its Decades shelf. A big library gets one dot for several
  books of the same year (2, 5, 10 and so on, shown under the line), so the
  chart stays readable.
- **Goals for one collection.** Year goal and Pages goal have a Collection
  setting: pick one and only its books count. The Year goal then has its
  own number, the whole collection to start with, so a TBR collection
  becomes "read all of these this year".
- **Ukrainian**, by [advokatb](https://github.com/advokatb).
- **Fixed: a style's theme staying behind.** With Dark Academia (or Cyber)
  picked under Theme, switching the Style to Cute or Default kept the brown
  (or black) page, tabs and headings under the new style's cards. A style's
  own theme now always goes when you leave the style: back to the theme you
  had before it, or to White.
- **Fixed: "On pace" unreadable on dark cards.** A Monthly challenge
  counting days drew its "On pace" pill in the card's ink colour with white
  text, so on dark cards (Dark, Cyber, Gothic) it was white on white. The
  text now goes dark on a light pill.
- **Fixed: "micro-module failed to load ... unexpected symbol" in
  Bookshelf's log** for `._alm_*.lua` files. They are hidden files a Mac
  leaves beside the old Bookshelf copy of Reading Log's cards in
  settings/bookshelf/micromodules (or leaves behind after them). Reading
  Log now removes those twins of its own old files when KOReader starts.
- **Fixed: Continue reading not growing on a taller Mini dashboard**
  ([#9](https://github.com/stevenzamora1/reading-log/issues/9)). Only the
  cover grew; the text stayed the same size, so a tall Mini dashboard had
  small text in a lot of empty space while the Control centre beside it
  grew. Continue reading and Reading and today's rings now scale their
  title, author, progress bar, figures and rings with the card's height,
  and the cover can take a little more of the width.

## 1.4.0

- **One plugin for Simple UI and Bookshelf.** Reading Log is now a KOReader
  plugin, `readinglog.koplugin`, that works with either home screen: Simple
  UI as before, and Bookshelf 6.0 or newer, which loads the cards from the
  plugin's `bookshelf_modules` folder. It installs and updates like any
  other plugin (copy the folder into `plugins`, the App Store plugin, or
  Tools > Reading Log > Check for updates), with no files to copy into
  Bookshelf's settings. Both home screens share one settings file,
  `settings/readinglog.lua`. The micromodules zip is gone.
- **Moving from the Bookshelf micro-modules version:** your settings are
  copied across on the first start, and your Bookshelf layouts keep their
  cards (they have the same names). Reading Log then offers to remove the
  old copy in `settings/bookshelf/micromodules`, which Bookshelf would
  otherwise keep using, and asks you to restart.
- **Bookshelf's card colours:** a card you give colours of its own with
  Bookshelf's palette icon now shows them, even with Look and colours set to
  "Framed, in the theme" (issue #4).
- **Bookshelf's book calls:** opening a book and showing its book menu use
  Bookshelf's own `ctx.open_book` and `ctx.show_book` (Bookshelf 6.0.2 and
  newer), and taps in the full-screen view go by where Bookshelf says the
  card is. Older Bookshelf versions work as before (issue #5).
- With Bookshelf, times now follow KOReader's 12- or 24-hour clock like
  every other card and Bookshelf's own clock, and French is available too.
- **Quote of the day: Another is random now.** It used to step to the next
  highlight of the same book, so it read through a book in order. Now it
  picks any highlight at random, never the one just shown, and never more
  than two in a row from one book while you have others. Quote of the day 2,
  3 and 4 keep the same two-in-a-row rule. With Bookshelf, the day still
  starts on the same quote as Bookshelf's own card.
- Brazilian Portuguese: "this week against last" sentences read correctly
  ("nem na semana passada").
- **Device**, a new card: the battery large, then storage free, the memory
  KOReader is using, Wi-Fi and the front light, each with a level bar (red
  when storage or memory is nearly full, or the battery low). It reads them
  once a minute while it's on screen and redraws only when something
  changed. Four looks: Plain, Hearts (Cute: a heart that empties as the
  battery runs down, and pastel pills), System monitor (Cyber: a segmented
  ring and a readout) and Candle (Dark Academia: a candle burning down
  beside a ledger). Tap it for KOReader's battery statistics. A reader with
  a style already on gets its Device look too.
- **Lifetime pages**, a new card: every page you've ever turned in
  KOReader, how many a day on average, a bar to the next round number, and
  this year's, this month's and this week's pages. Four looks: Plain, Hearts
  (Cute), Data counter (Cyber) and Ledger (Dark Academia). It can go on any
  Dashboard page.
- **Ornaments**, five new modules with no card: they hang straight on the
  wallpaper, or stand on Bookshelf's shelf among your books, each with a
  look for every style. **Books this year** (books in dark cloth with the
  count standing on top in ivory figures, a heart sticker, a glitch billboard or a
  brass plaque, with a title of your own if you want one), **Streak flame**
  (a flame that grows with your streak, a heart with a flame, a neon flame
  or a candle that stands taller), **Letter board** (your own words on a
  felt letter board, a light box, an LED marquee or a chalkboard, stars on or
  off), **Today's pages** (a till receipt, a sticky note, a heart monitor
  or a library card with the last few days) and **Pages turned** (every
  page you've read, or this year's: a flip counter, a pink banner, a data
  counter or an open book). A reader with a style already
  on gets their looks too.
- **Reader panel** (off until switched on in Tools > Reading Log): the
  reader's top menu opens on a small panel: the cover, title and author,
  two lines of figures (the page, percent, time left and this book's time
  and days; then today's pages, time and streak in the colours of today's
  rings beside them), a thin progress bar (this week's rings if you want
  them), and a row of buttons in your style. Three buttons as it
  comes (Wi-Fi, bookmarks, light), up to eight, each with any action from
  KOReader's gesture list and an icon of your choice: a glyph, one of
  KOReader's icons, or a PNG, JPEG or SVG of your own. Every part can be
  switched off. Tap the open tab to come back to it. Quick to open: the
  numbers come from a small read of today's statistics and what's in
  memory.
- **Today's figures on the home screen count the reading you've just done.**
  Bookshelf 6 keeps a book open behind the shelf for a while after you go
  home, and KOReader only saves that sitting's pages when the book really
  closes, so the cards showed the figures from before it until KOReader
  restarted. They now take in what the open book hasn't saved yet. The
  ornaments on Bookshelf's top panel also look once a minute and redraw when
  a figure they show changes.
- **Continue reading starts with the book you're reading**, the same one
  as Bookshelf's top card: the book open in the reader, or opened last,
  even one you've only just started (it used to wait for the book to pass
  0% and be saved, so the book before it showed first). Its progress is
  the one the reader has now. A book marked finished or on hold, or read
  to the end, still moves on to the next.
- **Library stats count books the way Bookshelf does.** With Bookshelf,
  each book counts under the status Bookshelf gives it, so the figures match
  its own Shelf size card. A book marked New (or, with older Bookshelf
  versions, one with no status) used to count as Reading if it had a
  percentage left in it, so Reading came out higher than Bookshelf's count.
  Continue reading follows the same rule.
- **Simple UI: no white box round framed cards.** A card on its own that
  draws its own frame (Cyber, Dark Academia, or Cards on their own set to
  framed) and the ornaments no longer sit inside Simple UI's module box, so
  there's no margin of Simple UI's colour round them over a wallpaper. The
  other cards sit in Simple UI's box as before.
- **Copying from a Mac:** the hidden `._` files a Mac leaves beside every
  file it copies onto the e-reader are removed from the plugin's folder when
  KOReader starts, so Bookshelf no longer logs "micro-module failed to load"
  for each of them.
- **Style: Cyber**, a third style beside Default and Cute: a black page in
  neon yellow and cyan, cards with two corners cut off, and every card's
  cyber look at once. Rings become rings of segments that light up (a
  missed day in red), Continue reading a HUD with the cover in corner
  brackets and a segmented progress bar, the Book club a data stream, the
  Year goal a terminal syncing your latest finished books over a segmented
  bar (SYNC COMPLETE at your goal, or shards if you'd rather), the Monthly
  challenge a neural network the signal moves through link by link as you
  read (a step
  every 1.3% or so, the output node firing in magenta at 100%), the quote
  cards a terminal window, the cover calendars covers in
  brackets with the time read on a tag coloured by how long you read,
  Reading trends a diagnostics readout with warning stripes on Worth a look,
  the charts neon bars and straight lines, Today's timeline a skyline, and
  the Finish forecast a countdown ("T-8"). The clock and page titles get a
  glitch, and the tabs and buttons go square. Default puts your theme and
  accents back. Each look can also be picked on its own, in any theme, light
  or dark. The Cyber drawings live in a file of their own that is only read
  when something uses them.
- **Cyber** theme and two neon accents (yellow and cyan) in Look and colours.
- **Style: Dark Academia**: parchment cards on a dark study's page, set in
  a serif, square corners with a thin brass rule inside, and every card's
  dark academia look at once. Rings become pocket watches (a hand each for
  pages, minutes and streak, the covered part of the face washed in its
  colour, the hand back at XII at the goal), Continue
  reading hangs its cover in a gilt frame with a brass plate and writes your
  progress with a fountain pen, the Book club keeps a tally and stamps
  finished picks, the Year goal is an ink sketch of a globe whose triangles
  are shaded in as you read (and gets a brass equator when you reach it),
  the Monthly challenge is a chess board (the Immortal Game, Anderssen
  against Kieseritzky, 1851, plays out from the starting position as you
  read, one move every 2% or so, with a king in check marked, and ends in
  White's checkmate at 100%, the black king knocked over on an oxblood
  square), the quote cards are manuscript pages
  with a big initial and a wax seal, the cover calendars hang in gilt frames,
  Reading trends are library catalogue cards, every bar chart is a row of
  candles (only today, or this month, lit), line charts are engraved with
  hatching under the line and a wax seal on the latest point, Year in covers
  is a gallery wall of gilt frames, Today's timeline is a celestial
  chart from sun to moon, and the Finish forecast is an almanac entry
  ("Tuesday, 3 November"). The tabs are names underlined in brass. Default
  puts your theme and accents back, and each look can also be picked on its
  own. Like Cyber, its drawings are only read when something uses them.
- **Dark Academia** theme and two accents (oxblood and brass).
- Reading trends shows the year's figure as "year: 43".

## 1.3.0

- **Cover calendar:** the month's pages, books and time read along the top,
  then every day with the cover of the book you read most that day and the
  time read under it; a second book fans out behind it. Tap a day for its
  books. It has its own Dashboard tab, **Calendar**.
- **Week in covers:** this week's days with their covers in one row, as a
  card or a small card in the Mini dashboard.
- **Quote of the day 2, 3 and 4:** more quote cards, each with a random
  highlight of its own, never the same one as your other quote cards. Another
  on one doesn't change the others.
- The Cover calendar has a **Today** button, and bigger buttons all round.
- **Hearts instead of rings:** Activity, Week and Month rings and the Mini
  dashboard can show two hearts that fill up, the outer one with pages and
  the inner one with time. A day that misses its goals gets a broken heart.
- **Monthly challenge as a flower:** a peony whose petals colour in as you
  get closer to the month's goal, and sparkles when it's done.
- **Book club garden:** each pick's progress bar grows as a stem with
  leaves and a bud, ending in a flower, and finished covers get a dragonfly
  sticker.
- **Year goal as a jar of hearts:** a heart for each book finished; past the
  goal the lid pops off and the hearts heap over the rim.
- **Style: Default or Cute** in the Dashboard's settings switches every cute
  look on or off at once (hearts, flower, garden, jar, notebook paper,
  polaroids, scrapbook, sticky notes, cozy charts, the sky and the desk
  calendar).
- **Quote cards on notebook paper:** lined paper with a margin line, punched
  holes and washi tape on the corners.
- **Cover calendars as polaroids:** each day's cover in a white frame, a
  little crooked, with the time read written on it.
- **Continue reading as a scrapbook:** the cover as a taped polaroid and the
  progress bar as a vine.
- **Reading trends on sticky notes:** each trend on a pastel note with washi
  tape and a folded corner, a sprout, drooping leaf or sun instead of the
  arrows, and a highlighter swoosh under the figure.
- **Finish forecast as a desk calendar:** the finish date on a tear-off page
  with the day circled in a heart, and date stickers for the other books.
- **Cozy charts:** bars as book spines on a shelf with a heart on the best
  one, and lines with a soft hill, hearts on the points and a flower on the
  latest.
- **Today's timeline as a sky:** sun to moon, clouds for daytime sittings,
  stars for evening ones, and a heart over now.
- **Control centre:** a button can show a PNG or JPEG picture of your own
  instead of an icon: just the picture, with no tile behind it (its name
  turns the accent colour while the button is on).
- Room for eight Dashboard tabs.
- **Faster:** a card that hasn't changed is copied back from memory instead
  of drawn again, so going back to a tab, the clock's minute redraw and a
  closing menu redraw about twice as fast. The Cute drawings (polaroids,
  hearts, flowers, stickers) draw two to four times faster.
- **One step instead of two:** a Dashboard tab (or another month) is drawn
  whole in one go, instead of with gaps that fill in a moment later.
- **Easier on the battery:** turning a Dashboard tab no longer flashes the
  screen; it gets a quick update instead (KOReader still flashes every so
  often, by its own Full refresh rate, to clear ghosting). The minute redraw
  does about half the work, and the books you're reading and the year's
  books are worked out again when you open a book (or every few minutes),
  not every minute.

## 1.2.0

- **Languages:** Reading Log follows KOReader's interface language. Italian
  (thanks to [DevGizmo86](https://github.com/DevGizmo86), who also built the
  translation system), Spanish and Brazilian Portuguese. It uses the language
  KOReader is actually showing, including its automatic system language, and
  notes in KOReader's log which translation it loaded.
- Tab names and the Random pick heading get a little smaller instead of being
  cut off when a translation is longer.

## 1.1.0

- **Reading trends:** your last 90 days against your last year, like the
  Trends in Apple's Fitness app: time read, pages, reading days, session
  length, reading speed and books finished, sorted into Keep it going, Worth
  a look and Needs more data.
- **Monthly challenge:** one goal for the month as a big ring. It picks pages,
  minutes or reading days from your last three months, or you set your own,
  and shows how much each day still needs and whether you're on pace.
- **Finish forecast:** when you'll finish the book you're reading at your
  recent pace, the others you're in the middle of, and how many books your
  year is on pace for.
- **This week vs last:** like Apple Health, "You're averaging more minutes a
  day this week than last week", with a bar for each week. Time read, pages
  or both, and months or years instead of weeks.
- **Control centre:** one to eight buttons with icons for any action (lit up
  when they're on), plus brightness and warmth.
- **Library stats:** how many books you own, have read, are reading and
  haven't started.
- **Most-read authors:** by books finished or by hours read.
- **Random pick:** a book you haven't started, new every day, week or month
  or when you tap Another, from the whole library or one collection, and
  only the genres or authors you choose. In a series it only offers the next
  book.
- **Quote of the day:** one of your own highlights each day.
- **Today's timeline:** each sitting today along the day, and the book it was.
- Two new Dashboard pages: **Trends** (Monthly challenge beside Finish
  forecast, then Reading trends) and **Library** (Library stats, Random pick
  beside Most-read authors, Quote of the day). Any card can go on any page.
- **Pages of your own:** add pages to the Dashboard (up to seven tabs), move
  tabs, and put the whole Dashboard back as it came in one tap.
- **Mini dashboard:** one row of up to three small cards for the top of the
  home screen. As it comes: the book you're reading, with a small row of
  today's rings under its progress (pages, minutes and streak), then the
  Control centre. The library cards
  and Today's timeline can go in it too.

## 1.0.0

First public release.

- 21 cards for Bookshelf's home screen and full-screen view: Banner,
  Continue reading, Activity rings, Week rings, Month rings, Month totals,
  Pages per day, When you read, Longest reads (month), Longest reads (year),
  Time read by month, Books and pages, Year in covers, Year goal, Top genres,
  Book club, TBR shelf, Finish by, This week, Reading heatmap and Recently
  finished.
- A Dashboard that puts them together as three tabbed pages, Today, Yearly
  and Monthly, with every page editable on the device. The Monthly page steps
  back through the last twelve months.
- Cards on their own match Bookshelf's look, including its dark theme.
- Three themes (White, Dark, Paper) and twelve accent colours chosen for
  colour e-ink, with screen updates that clear ghosting.
- Any card can run a plugin, a KOReader action or a menu entry when tapped.
