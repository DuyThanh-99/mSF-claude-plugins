#!/usr/bin/env bash
# golden-rule against a small fixture repo.   tests/golden-rule.sh
set -u
source "$(dirname "$0")/lib.sh"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
R="$T/repo"; MAIN=packages/order/main/default; EXT=packages/order-ext/main/default
put() { mkdir -p "$(dirname "$1")"; printf '%s\n' "$2" > "$1"; }
fresh() {
  rm -rf "$R"; mkdir -p "$R"; cd "$R" || exit 1; git init -q -b develop .
  put $MAIN/classes/OrderService.cls 'public class OrderService { }'
  put $MAIN/lwc/orderModal/orderModal.html '<template></template>'
  put $EXT/classes/OldExt.cls 'public class OldExt { }'
  put $EXT/lwc/extCard/extCard.js 'export default class ExtCard {}'
  put $EXT/classes/LegacyExt.cls 'public class LegacyExt { }'
  put $MAIN/classes/Legacy.cls 'public class Legacy { LegacyExt e; }'   # known violation already on develop
  put $EXT/pages/ExtPage.page '<apex:page/>'
  put $EXT/quickActions/Order__c.Ext_Send.quickAction-meta.xml x
  put $EXT/labels/Ext.labels-meta.xml '<labels><fullName>Ext_Label</fullName></labels>'
  put $EXT/staticresources/extZip.resource-meta.xml x
  put $EXT/flexipages/Ext_Record_Page.flexipage-meta.xml x
  put $EXT/objects/EContract__c/EContract__c.object-meta.xml x
  put $EXT/objects/EContract__c/fields/Ext_Total__c.field-meta.xml x
  put $EXT/objects/EContract__c/fields/Status__c.field-meta.xml x      # Main has a field of that name too
  put $EXT/objects/Order__c/Order__c.object-meta.xml x                 # Ext extends a Main object
  put $EXT/objects/Account/Account.object-meta.xml x
  put $MAIN/objects/Order__c/Order__c.object-meta.xml x
  put $MAIN/objects/Order__c/fields/Status__c.field-meta.xml x
  git add -A; git commit -qm base; git checkout -qb feature
}
g() { OUT=$("$PLUGIN/bin/golden-rule" "$@" 2>&1); RC=$?; }

fresh; g; is "$RC" 0 "nothing changed"
fresh; put $EXT/classes/NewExt.cls 'public class NewExt { }'; g; is "$RC" 0 "new Ext class nobody names"
fresh; put $EXT/classes/NewExt.cls 'x'; put $MAIN/classes/Uses.cls 'public class Uses { NewExt a; }'; g; is "$RC" 1 "new Ext class named in Main"; has "$OUT" "'NewExt'" "names it"
fresh; put $MAIN/classes/OrderService.cls 'public class OrderService { OldExt x; }'; g; is "$RC" 1 "Main newly names an existing Ext class (uncommitted)"; has "$OUT" "OrderService.cls:1:" "with the line"; hasnt "$OUT" "LegacyExt" "develop's own violations are not this branch's"
fresh; put $MAIN/classes/OrderService.cls 'public class OrderService { OldExt x; }'; git commit -qam c; g; is "$RC" 1 "same, committed"
fresh; put $MAIN/lwc/orderModal/orderModal.html '<template><c-ext-card></c-ext-card></template>'; g; is "$RC" 1 "Main markup names an existing Ext LWC"; has "$OUT" "'extCard'" "maps the tag to the component"
fresh; put "$MAIN/classes/Brand New.cls" 'class B { OldExt x; }'; g; is "$RC" 1 "untracked Main file, name with a space"
fresh; put $MAIN/classes/OrderService.cls $'public class OrderService {\n// OldExt moved to Ext\n MyOldExtra y; }'; g; is "$RC" 0 "comments and longer names don't count"
fresh; put $MAIN/lwc/orderModal/orderModal.html '<template><c-ext-card-list></c-ext-card-list></template>'; g; is "$RC" 0 "c-ext-card-list is not c-ext-card"
fresh; put $MAIN/lwc/orderModal/__tests__/a.js 'import x from "c/extCard"'; g; is "$RC" 0 "__tests__ don't count"
fresh; g --all; is "$RC" 1 "--all reports what is already there"; has "$OUT" "'LegacyExt'" "--all names it"

echo "# every kind of component, and the MANAERP__ prefix"
names() {  # code in a new Main file, the component it names ("" = none)
  put $MAIN/classes/Uses.cls "$1"; g
  if [ -n "$2" ]; then is "$RC" 1 "$1"; has "$OUT" "'$2'" "$1"; else is "$RC" 0 "$1: $OUT"; fi
}
fresh
names 'x = $Label.c.Ext_Label;' Ext_Label
names 'x = $Resource.extZip;' extZip
names '<content>Ext_Record_Page</content>' Ext_Record_Page
names 'MyOldExt a; OldExt b;' OldExt
names '<url>/apex/MANAERP__ExtPage</url>' ExtPage
names '<url>/apex/XMANAERP__ExtPage or MANAERP__ExtPage2</url>' ''
names '<name>MANAERP__Order__c.MANAERP__Ext_Send</name>' Order__c.Ext_Send
names '<name>Order__c.Ext_Send</name>' Order__c.Ext_Send
names 'new EContract__c();' EContract__c
names 'SELECT Id FROM MANAERP__EContract__c' EContract__c
names 'SELECT EContract__r.Name FROM Order__c' EContract__c
names 'SELECT Ext_Total__c FROM X' Ext_Total__c
names 'SELECT Status__c, Account.Name FROM Order__c' ''
fresh; put $MAIN/webLinks/Open.webLink-meta.xml '<url>/apex/MANAERP__ExtPage</url>'; git add -A; git commit -qm c; g --all; has "$OUT" "'ExtPage'" "--all finds a prefixed name"
fresh; put $EXT/objects/EContract__c/EContract__c.object-meta.xml changed; put $MAIN/classes/Uses.cls 'EContract__c c;'; git add -A; git commit -qm c; g; is "$RC" 1 "a changed Ext object named in Main"
# moved with plain mv: the index still lists the Main copy
fresh; mkdir $EXT/objects/Order__c/fields; mv $MAIN/objects/Order__c/fields/Status__c.field-meta.xml $EXT/objects/Order__c/fields/; put $MAIN/classes/Uses.cls 'o.Status__c = 1;'; g; has "$OUT" "'Status__c'" "a field moved to Ext but not staged"

fresh; mv $EXT/classes/OldExt.cls $MAIN/classes/; g; is "$RC" 0 "a class moved to Main but not staged: $OUT"; g --all; hasnt "$OUT" "'OldExt'" "same, --all"
fresh; git config diff.renames copies; seq 1 20 > $MAIN/classes/Big.cls; git add -A; git commit -qm b; git branch -f develop
{ cat $MAIN/classes/Big.cls; echo 'OldExt y;'; } > $MAIN/classes/Copy.cls; echo 21 >> $MAIN/classes/Big.cls; git add -A; git commit -qm c; g; is "$RC" 1 "a copied file, with diff.renames=copies"
fresh; put "$EXT/layouts/Order__c-注文.layout-meta.xml" x; put $MAIN/classes/Uses.cls 'x = Order__c-注文;'; g; is "$RC" 1 "a name that isn't ASCII"
fresh; printf 'String s = "\351\350"; OldExt y;\n' > $MAIN/classes/A.cls; put $MAIN/classes/Z.cls 'OldExt z;'; LC_ALL=en_US.UTF-8 g; is "$RC" 1 "a line that isn't UTF-8"; has "$OUT" "Z.cls:1:" "doesn't hide later hits"
fresh; put $MAIN/classes/OrderService.cls $'class A {\n++ OldExt.count;\n OldExt x;\n}'; g; has "$OUT" "OrderService.cls:2:" "an added line that starts with ++"; has "$OUT" "OrderService.cls:3:" "and the line after it"

echo "# how a hit is printed"
L="$MAIN/layouts/My Page Layout.layout-meta.xml"
fresh; put "$L" $'<a>\n\t<b>OldExt</b>'; git add -A; git commit -qm c; g; has "$OUT" "$L:2:"$'\t<b>OldExt</b>' "committed path with spaces, code with a tab"
git config diff.noprefix true; g; has "$OUT" "    $L:2:" "diff.noprefix keeps the whole path"

echo "# exit status"
chk=scripts/flexipage-assignment-update/check-no-main-lightning-component-overrides.mjs
fresh; put $chk 'process.exit(1)'; g; is "$RC" 1 "the override check fails"
fresh; put $chk 'console.log("overrides ok")'; g; is "$RC" 0 "the override check passes"; has "$OUT" "overrides ok" "its output is shown"
fresh; git branch -D develop -q; g; is "$RC" 2 "no develop to compare with"; has "$OUT" "Cannot find develop" "says why"
cd "$T" || exit 1; g; is "$RC" 2 "outside a repo"
summary
