local alpha = require('alpha')
local dashboard = require("alpha.themes.dashboard")
local art = {



"⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⡿⠋⠀⠀⠀⠀⠀⠀⠀⢀⢤⠖⠛⠈⠭⢀⣭⣍⠫⠯⣅⠠⢠⢠⡠⠦⠜⢆⢤⢢⡆⠀⠀⠀⠀⠀",
"⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⠟⠋⠀⠀⠀⠀⠀⠀⠀⠀⠀⠈⢛⡔⠂⠒⠂⣉⣟⠧⣄⣀⣠⣦⡳⠁⠀⠀⠀⠀⠀⠉⠀⠀⠀⠀⠀⠀",
"⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⡿⠁⠀⠀⠀⠀⡀⠀⡀⠀⢀⢄⢶⣩⠔⣂⢊⢊⢫⡟⣴⠎⠁⠐⡄⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀",
"⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⠋⠀⠀⠀⠀⠠⡌⢒⢘⠦⢌⡆⣪⠍⠁⠨⢅⣀⣀⣭⣥⡍⠀⠈⢷⣤⡵⣥⣄⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀",
"⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⡿⠃⠀⠀⢀⢄⡄⠭⡃⡡⡘⢮⢾⣾⠄⠀⠀⠹⣶⣷⣿⡿⠋⠀⠀⠀⠀⢻⣿⡜⣿⡦⢀⣤⣤⡀⠀⠀⠀⠀⠀⠀⠀",
"⣿⣿⣿⣿⣿⣿⣿⣿⣿⠟⠛⠉⠉⠉⣽⣿⣿⣿⣿⣿⣿⡿⠁⠀⢀⡴⠓⡃⡃⠐⠬⠗⠊⠁⠀⢀⣀⠀⠀⢀⠀⠀⢀⠀⠀⠀⠀⠀⠶⣿⣿⢣⢿⡇⣿⣿⡛⣿⡆⠀⠀⠀⠀⠀⠀",
"⣿⣿⣿⣿⣿⣿⣿⠟⠁⠀⠀⠀⠀⠀⣿⣿⣿⣿⣿⣿⠟⠁⠀⠀⢈⡇⠈⣌⠙⠁⠀⠀⠀⠀⠀⠋⠃⠀⠀⠃⠀⠀⠸⠀⣏⢀⢀⡀⠀⠀⠀⠀⢸⣿⡀⠛⢁⣿⡇⠀⠀⠀⠀⠀⠀",
"⣿⣿⣿⣿⣿⣿⠋⠀⠀⠀⠀⠀⠀⠀⠉⠛⠛⠛⠋⠉⠀⠀⠀⠀⠟⡑⠝⠋⠀⢀⠀⠤⣌⣶⣝⠅⣨⣿⣶⣶⣿⣾⣶⣦⣋⢹⢈⢉⣑⢀⡀⠀⠘⣿⣿⣿⣿⣿⣣⣶⣶⣄⠀⠀⠀",
"⣿⣿⣿⣿⡿⠁⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⣘⡑⠳⣗⣾⣿⣿⣛⣣⠙⣫⢿⢟⣯⣛⣛⣿⣭⣶⠶⠮⠓⠙⠂⠀⠈⠛⢛⣻⣅⠿⡋⡝⣿⡆⠀⠀",
"⣿⣿⣿⣿⠃⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⣠⣞⡭⠾⢰⣿⣿⣿⣿⣿⣿⣩⡌⡱⡙⠿⠛⣋⠉⠱⠒⢿⣿⣿⣦⡲⡡⡀⠀⠘⣿⣿⣷⣯⣾⣿⡇⠀⠀",
"⣿⣿⣿⡏⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⢐⠱⠮⠀⠔⠒⠈⡉⣉⡝⠙⠛⠙⢟⣿⠱⡊⠀⢂⣉⣉⠉⠟⢦⡙⣿⣿⣹⡌⠑⠀⠀⠈⠻⢿⡿⠿⠋⠀⠀⠀",
"⣿⣿⣿⡇⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠁⠀⠀⠀⠀⠀⠀⠀⠀⠀⠉⠈⠀⠀⠀⠀⠀⠈⠘⠹⢻⡿⡿⢦⣄⢛⢹⣟⣕⡇⠘⠁⠀⠀⠀⠀⠀⠀⠀⠀⠀⢀",
"⣿⣿⣿⣇⠀⠀⠀⠀⠀⠀⠀⠀⡀⠀⠀⠀⠀⠀⠀⡀⠄⠀⠀⠀⠀⠀⠀⢀⣀⣠⣤⣤⣤⣤⣄⣀⠀⠀⠀⠀⠀⠀⠀⠀⠈⠛⠶⣝⣻⡮⢽⣻⡇⠀⠰⠄⠀⠀⠀⠀⠀⠀⠀⠀⢸",
"⣿⣿⢿⣿⡀⠀⠀⠀⠀⠀⠀⠘⡈⠐⠀⠀⠀⠒⠈⠀⠀⠀⠀⣀⣤⢶⣾⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣶⣤⣀⠀⠀⠀⠀⠀⠀⠀⠈⠙⠳⠿⢿⠇⢀⠠⠁⠀⠀⠀⠀⠀⠀⠀⠀⠀",
"⣿⣿⣆⣿⣧⡀⠀⠀⠀⠀⠀⠀⠈⠂⠀⠀⠀⠄⠄⣠⡠⢀⣝⣿⣿⠾⠟⠛⠉⠙⠉⠙⠛⠛⠿⢿⣿⣿⣿⣿⣷⣤⣀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⡠⠀⠀⠀⠀⠀⠀⠀⠀⠀",
"⣿⣿⣿⣿⣿⣿⣦⡀⠀⠀⠀⠀⠀⠀⢀⠀⠀⠀⠀⡇⡃⢸⡿⠟⠁⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠈⠙⠿⣿⣿⣿⣿⣷⢆⠀⢀⡀⣀⢀⠀⠀⠠⠐⠈⠀⠀⠀⠐⠂⠀⠀⠀⠀⠀",
"⣿⣿⣿⣿⣿⣿⣿⣿⣷⣦⣤⣄⣀⡀⠀⠀⠀⠀⢸⢻⠑⠿⢡⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠙⣿⣿⢟⣿⣶⡥⠘⡛⣽⡼⡿⠀⠀⠀⠀⠀⠀⠀⠀⠀⠑⢀⠀⠀⠀",
"⣿⣿⣿⣿⣿⣿⡿⣿⣿⣿⣿⣯⣥⣤⡄⠀⠀⠀⣼⡿⠀⢇⠇⠆⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠈⢵⣿⣿⢿⣤⢁⣎⢧⢣⡇⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠁⠂⠀",
"⣿⣿⣿⣿⣿⣿⣿⣿⣿⣟⠿⠿⠟⠋⠀⠀⠀⢀⣿⠇⠀⠈⠪⠀⠀⠀⠀⠀⢀⣀⢀⢀⠀⠀⡀⣀⠀⠀⠀⠀⠀⠈⣫⣷⡿⣣⣿⢞⢮⣿⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⢐⠀⠀⠀",
"⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣷⣄⣀⠀⠀⠀⠀⢸⣿⠀⠀⠀⠀⠀⠠⢲⡌⣩⣅⣊⣦⣵⢌⠤⣺⢐⠛⡥⣀⡀⠀⠀⠻⢟⣵⣿⡯⣳⣿⡇⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠈⠁⢀⠀",
"⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⠟⠋⠁⠀⠀⠀⠀⢸⣿⠀⠀⠀⣠⣤⣼⣿⣿⣿⣿⣿⣿⣿⣿⣿⣧⣤⣉⣀⠉⢠⠀⠀⣠⣿⣿⡟⣡⣿⣿⠃⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠈",
"⣿⣿⣿⠿⠟⠛⠛⠛⠋⠉⡂⠀⠀⠀⠀⠀⠀⣸⡯⠀⣀⣀⣛⣛⣿⣟⣛⣻⣿⠿⣿⣿⣿⣿⣿⣿⣿⣿⣷⣮⢖⣴⣿⣿⣿⣿⣿⣿⣿⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠄⠀⠁⠀",
"⠟⣩⣴⣞⣷⡄⠀⠀⠀⠀⠀⠂⠀⠀⠀⠀⠀⣿⣧⢿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣷⣶⣯⣽⡛⡿⢿⣿⢟⣵⣿⣿⣿⣿⣿⣿⣿⣿⡇⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠈⠀⠒",
"⣿⣿⣿⡪⠡⣌⠀⢀⠄⠀⠀⠀⠀⠀⠀⠀⠀⢹⡿⣮⡛⢿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⡿⣟⣯⣾⣿⣿⣿⣿⣿⣿⣿⠛⡭⣑⠁⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⣀⡀⠐",
"⠁⠹⣿⣿⣷⠏⠄⠀⠈⠀⠉⠁⠀⠀⠀⠀⡊⡿⣶⣝⠿⣷⣶⣶⣭⣭⣍⣛⣛⣛⣻⣭⣭⣶⢿⣻⣿⣿⣿⣿⣿⣿⢧⢫⠍⠚⠩⢀⠀⠀⣀⡀⠀⠀⠀⠀⠀⠀⠀⠈⠗⢉⣝⡳⠶",
"⣆⢀⠹⣿⣿⡖⢀⠄⠀⠀⠀⠠⠀⠂⢁⠀⢬⣒⢭⣻⡟⣖⣭⣽⡛⣛⣛⣩⣏⣉⣯⣽⣷⣾⣿⣿⣿⣿⡯⠏⣪⡎⠩⠞⣉⠡⢄⡐⠀⣼⢻⣿⡟⣿⣶⣶⣦⠀⠀⠀⠀⠂⠈⠀⠀",
"⡹⡄⡠⢻⠏⠀⡤⠀⠀⠀⠀⠀⠀⠀⠘⠀⠈⠈⢹⣜⡉⡳⢺⣏⢻⠙⣟⢻⡟⠿⡿⣻⠻⠗⢋⡞⢚⡀⠐⠋⣃⡀⢀⢒⡈⠙⣦⡼⢰⢇⠅⡷⢹⣻⢇⠷⠁⠀⠀⠀⠀⠀⠀⠀⠀",
"⣧⣧⠃⣰⣀⠒⠀⠄⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠈⡁⠑⠘⠙⠛⠂⢏⠋⣦⣦⡇⠋⠁⠈⠿⠓⠈⠓⡊⣁⡭⡠⣁⢁⣴⣿⣿⢧⣟⣔⢥⣇⣾⣦⣾⣿⠃⠀⠀⠀⠀⠀⠀⠀⠀",
"⣿⢿⠀⢘⠫⡪⡠⡁⠀⠀⠀⠀⠀⠀⠀⠌⠀⠁⠄⠀⣿⡄⢶⣜⣀⣀⠰⠀⠀⠀⣠⠖⡀⡢⠊⠀⡠⠊⣋⠄⠈⠘⣵⣿⣿⡿⢋⡿⢍⢁⢸⣿⣿⣿⣿⣿⠀⠀⠀⠀⠀⠀⠀⠀⠀",
"⣿⡸⠂⢸⣿⡲⠄⠂⠀⠀⠀⠀⠀⠀⠀⠀⠀⡠⣀⢀⣿⣿⠀⣿⣿⣿⣿⣷⡂⢋⡗⣠⣾⣶⢢⣪⣶⠯⣃⠦⢮⢛⢋⡡⣂⠠⣼⠃⠢⠁⣿⣿⣿⣿⣿⡇⠀⠀⠀⠀⠀⠀⠀⠀⠀",
"⡏⡇⡄⢻⣿⣯⠠⠂⠀⠀⠀⣀⡤⠤⡨⣡⡞⣈⠍⢘⢛⠿⣿⣿⣿⣿⣿⣿⣥⠾⠻⣛⣋⣧⣭⣽⣶⣶⣾⣿⣿⣿⣿⡷⠾⣱⠇⡐⠐⣼⣿⣿⣿⣿⡿⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀",
"⢻⠁⣀⣸⡿⢄⡶⢀⣤⣶⣿⣏⠀⣠⡶⣿⡷⢌⣿⣿⢓⣶⠭⣼⢆⡍⢩⣵⣶⣿⣿⣿⣿⣿⣿⣿⣿⣿⢿⣟⠻⠽⠓⠁⣴⢇⢀⣙⣒⣛⣛⣛⣛⣋⠫⣤⠤⠄⠀⠠⠀⠄⠀⠀⠀",
"⡏⢁⣀⡟⠔⡀⡆⣿⣿⣿⣿⠽⢀⢿⣿⣨⢎⣾⣿⢳⣿⣿⢳⡏⡾⠉⢛⣛⣛⣛⠻⣿⣉⡭⢽⣖⠾⣝⡷⢜⣪⠖⢀⣾⠋⢼⣸⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣇⠀⠀",
"⠓⠂⣼⡁⢎⠅⠀⣞⣿⠩⠚⠀⢎⣷⡿⠓⣼⣿⡟⣿⣿⣿⢸⢰⡧⠪⢭⣝⣓⣾⣭⣿⡶⢟⣛⣭⣽⣶⣿⢏⠁⢠⡿⠋⣀⠈⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⡇⢀⡐",
"⣤⣿⡟⠁⡄⠁⢡⣿⡏⠀⠀⣠⣿⠏⡠⣁⣿⣿⡇⣿⣿⣿⡼⣼⡇⠀⠿⣿⣿⣿⣿⠛⠠⠙⣿⣿⣿⣿⡇⠀⢸⣿⠁⠁⠀⠃⣿⣿⣿⣿⣿⣿⣿⢿⢻⠛⢻⣿⣿⣿⣿⣿⡇⢠⣇",
"⣿⢟⣇⡐⡡⣠⣿⠟⠁⣀⣾⡿⢫⡾⣡⢹⣿⣿⣇⣿⣿⣿⣧⣹⡇⠀⠀⡛⠋⠉⢍⡴⠃⣠⣿⣿⣿⣿⠧⡁⣾⠟⠏⠕⠀⠆⣿⣿⣿⣿⣿⣿⣿⢨⢸⢈⣺⣿⣿⣿⣿⣿⡇⠈⠙",
"⠓⠃⢀⡤⠘⣿⢇⣰⣾⣿⡟⣱⣿⣑⣾⢸⣿⣿⣿⣸⣿⣿⣿⣷⣂⢿⡶⢀⣴⢞⡩⠖⣱⣿⣿⠿⢋⣥⡾⠃⣿⢳⡒⢨⢁⢃⢿⡏⣿⡟⡙⢩⡏⢏⠭⡩⠏⠩⣹⢩⢹⣿⡇⠀⢀",
"⢀⢔⠏⡠⡴⣱⣿⣿⣿⡟⣼⣿⠣⣾⣿⣸⣿⣿⣿⣧⢻⣿⣿⣿⣶⡚⢵⡿⠚⣡⡲⣱⠟⠋⣒⣴⡿⠋⣠⡆⡿⢵⣶⣾⣶⡆⣹⣧⣶⣴⣦⣶⣶⣦⣾⣶⣧⣶⣾⣶⣷⣾⢰⣴⣿",
"⡗⣥⠞⢨⣾⣿⣿⣿⢯⣿⣿⠇⣰⣿⣿⡟⣿⣿⣿⣿⡜⣿⣿⣿⣿⣿⣌⠁⣴⣧⣧⡔⢁⣵⣿⢟⢤⣺⢏⠈⢸⡲⠿⠟⠛⢣⣸⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⡏⣿⣿",
"⣾⠃⣰⣿⣿⣿⣿⢯⣿⣿⣿⠋⠼⣿⣿⣿⢹⣿⣿⣿⣷⢹⣿⣿⣿⣿⣿⣷⣌⠻⡟⣴⣿⣿⢡⡲⣵⡇⣱⠈⠁⠀⠀⠀⠀⠠⢿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⠁⢻⣿",
"⠏⢲⣿⣿⣿⣿⡟⣾⣿⣿⣿⣧⠇⣿⣿⣿⡞⣿⣿⣿⣿⣇⢿⣿⣿⣿⣿⣿⣿⣷⡙⣿⣿⣯⡳⣽⣿⣼⣿⠀⠀⠀⠀⠀⠀⣴⣶⣦⣤⠀⠒⠂⠉⠉⠒⠛⠛⢛⣶⡶⣲⣶⢞⣢⢙",
"⣾⢼⣿⣿⣿⣿⡇⢹⣿⣿⣿⣿⣷⣿⣿⣿⣧⣿⣿⣿⣿⣿⡼⣿⣿⣿⣿⣿⣿⣿⣷⡘⣿⣧⢱⣿⣿⣿⣟⠀⠀⠀⠀⠀⣼⣿⣿⡿⠃⠀⠀⠀⠀⠀⠀⠀⠀⣾⣟⣾⣟⣱⡿⣱⣟",
}

-- Fitting the screen: the art is 63x42 braille cells. With room for it plus the spaced-out buttons
-- (>= 70 rows) it is shown as is; with less, it is redrawn smaller (each cell is a 2x4 dot grid,
-- so the dots are resampled) down to 14 rows; below that (phones) only the buttons, packed tight.
local DOT = { { 0x01, 0x08 }, { 0x02, 0x10 }, { 0x04, 0x20 }, { 0x40, 0x80 } } -- [row][col]
local dots, DW, DH                                         -- source dot grid, decoded once
local function decode()
	dots, DW, DH = {}, 0, #art * 4
	for r, line in ipairs(art) do
		local cps = vim.fn.str2list(line)
		DW = math.max(DW, #cps * 2)
		for c, cp in ipairs(cps) do
			local bits = (cp >= 0x2800 and cp <= 0x28ff) and cp - 0x2800 or 0
			for dy = 1, 4 do
				for dx = 1, 2 do
					if bit.band(bits, DOT[dy][dx]) ~= 0 then
						dots[((r - 1) * 4 + dy - 1) * 10000 + (c - 1) * 2 + dx - 1] = true
					end
				end
			end
		end
	end
end

local cache = {}
local function scaled(rows)
	if rows >= #art then return art end
	if cache[rows] then return cache[rows] end
	if not dots then decode() end
	local f = rows * 4 / DH
	local H2, W2 = rows * 4, math.floor(DW * f / 2 + 0.5) * 2
	local out = {}
	for r = 0, rows - 1 do
		local cps = {}
		for c = 0, W2 / 2 - 1 do
			local bits = 0
			for dy = 1, 4 do
				for dx = 1, 2 do
					local ty, tx = r * 4 + dy - 1, c * 2 + dx - 1
					local y0, y1 = math.floor(ty / f), math.max(math.floor((ty + 1) / f), math.floor(ty / f) + 1)
					local x0, x1 = math.floor(tx / f), math.max(math.floor((tx + 1) / f), math.floor(tx / f) + 1)
					local on, n = 0, 0
					for y = y0, y1 - 1 do
						for x = x0, x1 - 1 do
							n = n + 1
							if dots[y * 10000 + x] then on = on + 1 end
						end
					end
					if n > 0 and on * 2 >= n then bits = bits + DOT[dy][dx] end
				end
			end
			cps[#cps + 1] = 0x2800 + bits
		end
		out[#out + 1] = vim.fn.list2str(cps)
	end
	cache[rows] = out
	return out
end

local function layout()
	local cols, lines = vim.o.columns, vim.o.lines
	local rows = math.min(#art, lines - 28, math.floor((cols - 2) / 63 * #art))
	local show = rows >= 14
	dashboard.section.header.val = show and scaled(rows) or {}
	local room = lines - (show and rows or 0)                  -- 11 buttons, blank lines if they fit
	dashboard.section.buttons.opts.spacing = room >= 28 and 1 or 0
	for _, b in ipairs(dashboard.section.buttons.val) do
		b.opts.width = math.min(50, cols - 2)
	end
end



dashboard.section.buttons.val = {
	dashboard.button("e", "  New file", ":ene <BAR> startinsert <CR>"),
	dashboard.button("f", "󰍉  Find file", ":lua require('fzf-lua').files() <CR>"),
	dashboard.button("t", "  Browse cwd", ":NvimTreeOpen<CR>"),
	dashboard.button("r", "  Recently used files", ":lua require('fzf-lua').oldfiles() <CR>"),
	dashboard.button("s", "󰯂  Browse scripts", ":e ~/scripts/<CR>"),
	dashboard.button("g", "  Lazygit", ":lua require('config.lazygit').open()<CR>"),
	dashboard.button("d", "  Dotfiles (lazygit)", ":lua local lg = require('config.lazygit'); lg.open(lg.dotfiles)<CR>"),
	dashboard.button("c", "  Config", ":e ~/.config/nvim/<CR>"),
	dashboard.button("m", "  Mappings", ":e ~/.config/nvim/lua/config/mappings.lua<CR>"),
	dashboard.button("p", "  Plugins", ":PlugInstall<CR>"),
	dashboard.button("q", "󰅙  Quit", ":q!<CR>"),
}

dashboard.section.footer.val = function()
  return vim.g.startup_time_ms or "[[  ]]"
end

dashboard.section.buttons.opts.hl = "Keyword"
dashboard.opts.opts.noautocmd = true
layout()
alpha.setup(dashboard.opts)
vim.api.nvim_create_autocmd("VimResized", {
	callback = function()
		layout()
		if vim.bo.filetype == "alpha" then pcall(vim.cmd, "AlphaRedraw") end
	end,
})
