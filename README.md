# AutoBand

Wholdar's maintained version of AutoBand for Return of Reckoning. Organize your warband, recruit missing roles, manage rank and kick rules, and save your preferred setup as templates.

## Install

Download from [Idrinth](https://tools.idrinth.de/addons/autoband/), or use the [RoR addon site](https://addons.returnofreckoning.com/). Extract the addon ZIP into `Interface\AddOns`, so it contains `AutoBand\AutoBand.mod`. Requires LibSlash.

The addon packages do not include external scripts.

## Use

Click the AutoBand icon and open **Warband**. Choose which channels your recruitment messages should go to and click **Search now**.

Use **Theme** in the header to switch between Blood & Iron (the default look), Wildwood and Moonrise.

The Recruit icon lets you advertise with one click. You can turn it off on the **Warband** tab.

Click **Arrivals** on the **Warband** tab to change the arrival order. For example, if someone disconnects and rejoins, you can give them their old spot back.

In **Recruitment**, choose a preset or write your own recruitment message. Hover over any tag to see what it does.
You can preview your message at the bottom of the page.

In **Templates**, tick **Career slots** and right-click a slot to reserve it for a specific career.
You can mix roles and careers in the same warband.

If AutoBand's tells trigger mutes, enable Block PMs or use `/ab nopm on`. `/ab nopm off` allows them again.

## Optional realm-rank data

For realm-rank checks, realm population stats and online-player lookups, download the two helper files from [optional](https://github.com/jmaartenson/AutoBand/tree/main/optional) and follow the [setup instructions](https://github.com/jmaartenson/AutoBand/blob/main/optional/README.md).

The poller runs outside the game and writes a small CSV file for the addon. Normal career-rank checks and warband features work without it.

## Changes and credits

See [CHANGELOG.md](https://github.com/jmaartenson/AutoBand/blob/main/CHANGELOG.md) for changes. Report problems in [Issues](https://github.com/jmaartenson/AutoBand/issues).

AutoBand builds on work by Differential, Eowoyn, Botanich, Talladego, Wholdar, Ninjas and Kpihuss.
