fx_version 'cerulean'
game 'gta5'
lua54 'yes'

author 'RikiCatte'

data_file "DLC_ITYP_REQUEST" "stream/**/**.ytyp"

shared_scripts {
    'shared/config.lua',
    'shared/utils.lua',
    '@ox_lib/init.lua',
    '@qbx_core/modules/lib.lua',
}

client_scripts {
    'client/main.lua'
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua'
}

ui_page 'ui/ui.html'

files {
    'ui/ui.html',
    'ui/js/*.js',
    'ui/style/*.css',
    'ui/img/*.png',
    'ui/fonts/SFPRODISPLAYBOLD.OTF',
    'ui/fonts/SFPRODISPLAYMEDIUM.OTF',
    'soundsEffects/**.mp3',
}