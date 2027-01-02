# AutoBand

Wholdar's maintained version of AutoBand for Return of Reckoning. Organize your warband, recruit missing roles, manage rank and kick rules, and save your preferred setup as templates.

## Install

Download from [Idrinth](https://tools.idrinth.de/addons/autoband/), or use the [RoR addon site](https://addons.returnofreckoning.com/). Extract the addon ZIP into `Interface\AddOns`, so it contains `AutoBand\AutoBand.mod`. Requires LibSlash.

The addon packages do not include external scripts.

## Use

Click the AutoBand icon and open **Warband**. Choose which channels your recruitment messages should go to and click **Search now**.
In either legacy layout, use **Tools** and **Manual Search**.

Click **Theme** to change the look. Blood & Iron, Wildwood and Moonrise use the sidebar.
**Legacy** brings back the four tabs from 0.9.84. **Old Legacy** has the three tabs from 0.9.82.
Both have a **More** button in the title bar for newer settings, including the recruitment editor.

With **Pause solo** checked, you can still open settings, edit templates and preview adverts. Warband actions resume when you join a party or warband if **Warband** is on. Realm ranks, population stats and the online monitor keep updating.

For a CR16-39 warband, set **Max CR** to 39 for each role under **Roles & ranks** (**Config** in either legacy theme), or type `/ab maxcr 39`. Tick **Rank requirement** to enforce it. A CR40 player can still lead.

To run `/ab org` from the AutoBand icon, tick **Left-click to organize** under **Role spread** or **More**.
Right-click the icon for **Open settings**, **Organize warband** or **Recruit now**.

The Recruit icon lets you advertise with one click. Turn it off under **Warband** or **More**.

Click **Arrivals** to change the arrival order, for example if someone disconnects and rejoins.
It's on **Warband** in the sidebar, **Tools** in Legacy and **More** in Old Legacy.

In **Recruitment**, choose a preset or write your own recruitment message. Hover over any tag to see what it does.
You can preview your message at the bottom of the page.

Tick **Career slots** in **Templates**. Right-click a slot to pick a career or its DPS variant.
You can mix roles and careers in the same warband. Use **DPS** for either type, or pick **mDPS** or **rDPS**.
Hover over a career icon to see its full name and role.

If AutoBand's tells trigger mutes, enable Block PMs or use `/ab nopm on`. `/ab nopm off` allows them again.

## Optional realm-rank data

For realm-rank checks, realm population stats and online-player lookups, download the two helper files from [optional](https://github.com/jmaartenson/AutoBand/tree/main/optional) and follow the [setup instructions](https://github.com/jmaartenson/AutoBand/blob/main/optional/README.md).

The poller runs outside the game and writes a small CSV file for the addon. Normal career-rank checks and warband features work without it.

## Changes and credits

See [CHANGELOG.md](https://github.com/jmaartenson/AutoBand/blob/main/CHANGELOG.md) for changes. Report problems in [Issues](https://github.com/jmaartenson/AutoBand/issues).

AutoBand builds on work by Differential, Eowoyn, Botanich, Talladego, Wholdar, Ninjas and Kpihuss.
