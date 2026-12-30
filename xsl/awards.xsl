<?xml version="1.0" encoding="UTF-8"?>
<!--
* SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
* SPDX-License-Identifier: MIT
-->
<xsl:stylesheet xmlns:xsl="http://www.w3.org/1999/XSL/Transform" xmlns:xs="http://www.w3.org/2001/XMLSchema" xmlns:z="https://www.zerocracy.com" version="2.0" exclude-result-prefixes="xs z">
  <xsl:key name="named-awards" match="fb/f[award and where[not(v)] = 'github' and who[not(v)] and who_name[not(v) and normalize-space(.) != ''] and not(stale or tombstone)]" use="who"/>
  <xsl:variable name="login-collation" select="'http://www.w3.org/2005/xpath-functions/collation/html-ascii-case-insensitive'"/>
  <xsl:function name="z:recipient-login" as="xs:string?">
    <xsl:param name="login" as="xs:string?"/>
    <!-- Do not turn absent or whitespace-only names into one recipient. -->
    <xsl:sequence select="if (normalize-space($login) = ('', $login)) then $login else replace($login, '^\s+|\s+$', '')"/>
  </xsl:function>
  <xsl:function name="z:same-login" as="xs:boolean">
    <xsl:param name="actual" as="xs:string?"/>
    <xsl:param name="expected" as="xs:string"/>
    <xsl:sequence select="compare(z:recipient-login($actual), z:recipient-login($expected), $login-collation) = 0"/>
  </xsl:function>
  <xsl:function name="z:account-source" as="xs:string">
    <xsl:param name="fact" as="element(f)"/>
    <xsl:sequence select="(z:value($fact/where), 'github')[1]"/>
  </xsl:function>
  <xsl:function name="z:account-key" as="xs:string">
    <xsl:param name="fact" as="element(f)"/>
    <xsl:sequence select="concat(z:account-source($fact), '|', if ($fact/who) then concat('id:', $fact/who) else concat('name:', z:recipient-login($fact/who_name)))"/>
  </xsl:function>
  <xsl:function name="z:same-account" as="xs:boolean">
    <xsl:param name="fact" as="element(f)"/>
    <xsl:param name="source" as="xs:string"/>
    <xsl:param name="id" as="xs:string"/>
    <xsl:param name="name" as="xs:string"/>
    <xsl:sequence select="z:account-source($fact) = $source and (if ($id != '') then $fact/who = $id else (not($fact/who) and z:same-login($fact/who_name, $name)))"/>
  </xsl:function>
  <xsl:function name="z:identity-login" as="xs:string">
    <xsl:param name="identity" as="element(f)"/>
    <xsl:variable name="login" select="($identity/name/v | $identity/name[not(v)])[normalize-space(.) != ''][1]"/>
    <xsl:sequence select="replace(string($login), '^\s+|\s+$', '')"/>
  </xsl:function>
  <xsl:variable name="configured-days" select="z:pmp('hr', 'days_of_running_balance', '28')"/>
  <!-- A numeric property can be exported as 7.0, but the duration must say P7D. -->
  <xsl:variable name="days" select="replace($configured-days, '^([0-9]+)\.0+$', '$1')"/>
  <xsl:variable name="weeks" select="xs:integer(ceiling(xs:float($days) div 7))"/>
  <xsl:variable name="since" select="xs:dateTime($today) - xs:dayTimeDuration(concat('P', $days, 'D'))"/>
  <xsl:variable name="facts" select="$fb/f[award and z:when(when) &gt; $since and z:when(when) &lt;= xs:dateTime($today) and is_human = 1]"/>
  <xsl:function name="z:monday" as="xs:date">
    <!--
    Takes week number (e.g. 4) and returns ISO-8601 date of the
    Monday of this week. Weeks counting starts from the n-th week
    before $today (total number of weeks is specified in
    the "days_of_running_balance" property of the "pmp/hr" fact. Thus,
    if the week number is 2 and there are 56 days of running balance, it is
    the 7th week back in the past from today.
    -->
    <xsl:param name="week" as="xs:integer"/>
    <xsl:variable name="d" select="xs:dateTime($today) - xs:dayTimeDuration(concat('P', ($weeks - $week) * 7, 'D'))"/>
    <xsl:variable name="dow" select="xs:integer(format-date(xs:date($d), '[F1]'))"/>
    <xsl:value-of select="xs:date($d) - xs:dayTimeDuration(concat('P', $dow - 1, 'D'))"/>
  </xsl:function>
  <xsl:variable name="week-starts" as="xs:dateTime*" select="for $i in 1 to $weeks return xs:dateTime(z:monday($i))"/>
  <xsl:function name="z:in-week" as="xs:boolean">
    <!--
    Takes date and week number (e.g. 4) and returns 'true' if the date is
    inside the week. Weeks counting starts from the n-th week before today.
    -->
    <xsl:param name="when" as="xs:dateTime?"/>
    <xsl:param name="week" as="xs:integer"/>
    <xsl:variable name="monday" select="if ($week ge 1 and $week le $weeks) then $week-starts[$week] else xs:dateTime(z:monday($week))"/>
    <xsl:variable name="sunday" select="$monday + xs:dayTimeDuration('P7D')"/>
    <xsl:value-of select="$when &gt;= $monday and $when &lt; $sunday"/>
  </xsl:function>
  <xsl:function name="z:payable" as="xs:integer">
    <xsl:param name="name" as="xs:string"/>
    <xsl:sequence select="z:payable('', $name)"/>
  </xsl:function>
  <xsl:function name="z:payable" as="xs:integer">
    <xsl:param name="id" as="xs:string"/>
    <xsl:param name="name" as="xs:string"/>
    <xsl:sequence select="z:payable('github', $id, $name)"/>
  </xsl:function>
  <xsl:function name="z:payable" as="xs:integer">
    <!--
    The amount payable to a user: what the latest "reconciliation" left as
    the balance, plus every award since that reconciliation was counted.
    Zero when the user has no reconciliation up to today.
    -->
    <xsl:param name="source" as="xs:string"/>
    <xsl:param name="id" as="xs:string"/>
    <xsl:param name="name" as="xs:string"/>
    <xsl:variable name="recs" select="$fb/f[what='reconciliation' and z:same-account(., $source, $id, $name) and z:when(when) &lt;= xs:dateTime($today)]"/>
    <xsl:variable name="latest" select="max(for $reconciliation in $recs return z:when($reconciliation/when))"/>
    <xsl:variable name="rec" select="$recs[z:when(when) = $latest][1]"/>
    <xsl:sequence select="if ($rec) then xs:integer(sum($fb/f[award and is_human = 1 and z:same-account(., $source, $id, $name) and z:when(when) &gt; z:instant(z:value($rec/since))]/award)) - xs:integer(z:value($rec/awarded)) + xs:integer(z:value($rec/balance)) else 0"/>
  </xsl:function>
  <xsl:function name="z:payables">
    <xsl:param name="name" as="xs:string"/>
    <xsl:sequence select="z:payables('', $name)"/>
  </xsl:function>
  <xsl:function name="z:latest" as="element()?">
    <!--
    Takes a few facts and returns the one that happened last. Like the weekly
    chart, it takes the last observation in document order when times tie.
    -->
    <xsl:param name="facts" as="element()*"/>
    <xsl:for-each select="$facts">
      <xsl:sort select="(z:when(when), xs:dateTime('1970-01-01T00:00:00Z'))[1]"/>
      <xsl:if test="position() = last()">
        <xsl:sequence select="."/>
      </xsl:if>
    </xsl:for-each>
  </xsl:function>
  <xsl:function name="z:payables">
    <xsl:param name="id" as="xs:string"/>
    <xsl:param name="name" as="xs:string"/>
    <xsl:sequence select="z:payables('github', $id, $name)"/>
  </xsl:function>
  <xsl:function name="z:payables">
    <!--
    Calculates the amount to be paid to a user, according to the information
    in current awards and previously posted "reconciliation" facts.
    -->
    <xsl:param name="source" as="xs:string"/>
    <xsl:param name="id" as="xs:string"/>
    <xsl:param name="name" as="xs:string"/>
    <xsl:variable name="recs" select="$fb/f[what='reconciliation' and z:same-account(., $source, $id, $name) and z:when(when) &lt;= xs:dateTime($today)]"/>
    <xsl:variable name="latest" select="max(for $reconciliation in $recs return z:when($reconciliation/when))"/>
    <xsl:variable name="rec" select="$recs[z:when(when) = $latest][1]"/>
    <xsl:choose>
      <xsl:when test="$rec">
        <xsl:for-each select="'awarded', 'since', 'balance', 'payout', 'when'">
          <xsl:variable name="n" select="."/>
          <xsl:if test="not($rec/*[name()=$n])">
            <xsl:message terminate="yes">
              <xsl:text>There is no '</xsl:text>
              <xsl:value-of select="."/>
              <xsl:text>' property in the fact</xsl:text>
            </xsl:message>
          </xsl:if>
        </xsl:for-each>
        <td class="right ff">
          <xsl:variable name="accumulated" select="xs:integer(sum($fb/f[award and is_human = 1 and z:same-account(., $source, $id, $name) and z:when(when) &gt; z:instant(z:value($rec/since))]/award))"/>
          <xsl:variable name="delta" select="$accumulated - xs:integer(z:value($rec/awarded))"/>
          <xsl:variable name="payable" select="$accumulated - xs:integer(z:value($rec/awarded)) + xs:integer(z:value($rec/balance))"/>
          <xsl:attribute name="title">
            <xsl:text>The last payout of </xsl:text>
            <xsl:value-of select="xs:integer(z:value($rec/payout))"/>
            <xsl:text> points has been made on </xsl:text>
            <xsl:value-of select="z:day(xs:date(z:when($rec/when)))"/>
            <xsl:text>, making the amount payable equal to </xsl:text>
            <xsl:value-of select="z:value($rec/balance)"/>
            <xsl:text>; since </xsl:text>
            <xsl:value-of select="z:day(xs:date(z:instant(z:value($rec/since))))"/>
            <xsl:text> you've accumulated </xsl:text>
            <xsl:value-of select="$delta"/>
            <xsl:text> points (</xsl:text>
            <xsl:value-of select="$accumulated"/>
            <xsl:text> - </xsl:text>
            <xsl:value-of select="xs:integer(z:value($rec/awarded))"/>
            <xsl:text>), that's why the amount payable now is </xsl:text>
            <xsl:value-of select="$payable"/>
          </xsl:attribute>
          <xsl:value-of select="$payable"/>
        </td>
      </xsl:when>
      <xsl:otherwise>
        <td>
          <xsl:comment>
            <xsl:text>There was no reconciliation (payouts) as of yet. </xsl:text>
            <xsl:text>The entire rolling balance may be paid.</xsl:text>
          </xsl:comment>
        </td>
      </xsl:otherwise>
    </xsl:choose>
  </xsl:function>
  <xsl:function name="z:award">
    <!--
    Converts a number to a "span" with a properly formatted monetary value.
    The span will have a "class" with the HTML color, according to the value.
    -->
    <xsl:param name="a" as="xs:integer"/>
    <span>
      <xsl:attribute name="class">
        <xsl:choose>
          <xsl:when test="$a = 0">
            <xsl:text>lightgray</xsl:text>
          </xsl:when>
          <xsl:when test="$a &gt; 0">
            <xsl:text>darkgreen</xsl:text>
          </xsl:when>
          <xsl:otherwise>
            <xsl:text>darkred</xsl:text>
          </xsl:otherwise>
        </xsl:choose>
      </xsl:attribute>
      <xsl:choose>
        <xsl:when test="$a = 0">
          <xsl:text>—</xsl:text>
        </xsl:when>
        <xsl:when test="$a &gt; 0">
          <xsl:text>+</xsl:text>
          <xsl:value-of select="$a"/>
        </xsl:when>
        <xsl:otherwise>
          <xsl:value-of select="$a"/>
        </xsl:otherwise>
      </xsl:choose>
    </span>
  </xsl:function>
  <xsl:function name="z:value" as="xs:string?">
    <xsl:param name="property" as="element()*"/>
    <xsl:variable name="value" select="($property/v, $property[not(v)])[1]"/>
    <xsl:sequence select="if (empty($value)) then () else string($value)"/>
  </xsl:function>
  <xsl:function name="z:td-award">
    <xsl:param name="a" as="xs:integer"/>
    <td class="ff right" data-text="{$a}">
      <xsl:copy-of select="z:award($a)"/>
    </td>
  </xsl:function>
  <xsl:template match="/" mode="awards">
    <xsl:apply-templates select="/fb" mode="awards"/>
  </xsl:template>
  <xsl:template match="/fb" mode="awards">
    <h2>
      <xsl:text>Awards</xsl:text>
    </h2>
    <xsl:choose>
      <xsl:when test="empty($facts)">
        <p class="darkred">
          <xsl:text>No awards since </xsl:text>
          <xsl:value-of select="z:day(xs:date($since))"/>
          <xsl:text> (</xsl:text>
          <xsl:value-of select="$days"/>
          <xsl:text> day</xsl:text>
          <xsl:if test="string($days) != '1'">
            <xsl:text>s</xsl:text>
          </xsl:if>
          <xsl:text> before today)</xsl:text>
          <xsl:variable name="total" select="count(/fb/f[award and z:when(when) &lt;= xs:dateTime($today)])"/>
          <xsl:if test="$total &gt; 0">
            <xsl:text>, while there </xsl:text>
            <xsl:value-of select="if ($total = 1) then 'is 1 award' else concat('are ', $total, ' awards')"/>
            <xsl:text> in total</xsl:text>
          </xsl:if>
          <xsl:text>.</xsl:text>
          <xsl:text> Either, you are having no activity in the project or the reporting is not configured correctly.</xsl:text>
        </p>
      </xsl:when>
      <xsl:otherwise>
        <xsl:apply-templates select="/fb" mode="awards-non-empty"/>
      </xsl:otherwise>
    </xsl:choose>
  </xsl:template>
  <xsl:template match="/fb" mode="awards-non-empty">
    <xsl:call-template name="script-with-cdata">
      <xsl:with-param name="content">
        <xsl:text>const weeks = </xsl:text>
        <xsl:value-of select="$weeks"/>
        <xsl:text>;</xsl:text>
      </xsl:with-param>
    </xsl:call-template>
    <xsl:call-template name="script-with-cdata">
      <xsl:with-param name="content">
        $(function() {
          $("#awards").tablesorter({
            sortList: [[2 + weeks, 1]]
          });
        });
      </xsl:with-param>
    </xsl:call-template>
    <table id="awards">
      <colgroup>
        <!-- Avatar -->
        <col style="width: 2.5em;"/>
        <!-- Award reason -->
        <col/>
        <xsl:for-each select="1 to $weeks">
          <!-- Weeks -->
          <col style="width: 4em;"/>
        </xsl:for-each>
        <!-- Run -->
        <col style="width: 4em;"/>
        <!-- Pay -->
        <xsl:if test="$fb/f[what='reconciliation']">
          <col style="width: 4em;"/>
        </xsl:if>
      </colgroup>
      <thead>
        <tr>
          <td colspan="{$weeks + 1}">
            <xsl:text> </xsl:text>
          </td>
          <td class="smaller center orange">
            <xsl:text>This week</xsl:text>
            <br/>
            <xsl:text>⬇</xsl:text>
          </td>
          <td colspan="{if ($fb/f[what='reconciliation']) then '2' else '1'}">
            <xsl:text> </xsl:text>
          </td>
        </tr>
        <tr>
          <th>
            <!-- Avatar -->
            <xsl:text> </xsl:text>
          </th>
          <th class="sorter">
            <xsl:text>Programmer / Award Reason</xsl:text>
          </th>
          <xsl:for-each select="1 to $weeks">
            <th class="right sorter">
              <xsl:variable name="week" select="xs:integer(.)"/>
              <xsl:variable name="d" select="xs:dateTime($today) - xs:dayTimeDuration(concat('P', ($weeks - $week) * 7, 'D'))"/>
              <xsl:variable name="iso" select="z:iso-week($d)"/>
              <xsl:variable name="w" select="xs:integer(substring-after($iso, '-W'))"/>
              <xsl:attribute name="title">
                <xsl:text>Week #</xsl:text>
                <xsl:value-of select="$w"/>
                <xsl:text> in </xsl:text>
                <xsl:value-of select="substring-before($iso, '-W')"/>
                <xsl:text>, starting on Monday </xsl:text>
                <xsl:value-of select="z:day(z:monday($week))"/>
              </xsl:attribute>
              <xsl:text>w</xsl:text>
              <xsl:value-of select="$w"/>
            </th>
          </xsl:for-each>
          <th class="right sorter">
            <xsl:text>Run</xsl:text>
          </th>
          <xsl:if test="$fb/f[what='reconciliation']">
            <th class="right sorter">
              <xsl:text>Pay</xsl:text>
            </th>
          </xsl:if>
        </tr>
      </thead>
      <tbody>
        <xsl:for-each-group collation="{$login-collation}" select="$facts | $fb/f[what='reconciliation']" group-by="z:account-key(.)">
          <xsl:sort select="sum(current-group()/award)" data-type="number" order="descending"/>
          <xsl:variable name="source" select="z:account-source(.)"/>
          <xsl:variable name="id" select="string(who)"/>
          <xsl:variable name="identities" select="$fb/f[what='who-has-name' and who=$id and z:account-source(.)=$source and (not(when) or z:when(when) &lt;= xs:dateTime($today)) and z:identity-login(.) != '']"/>
          <xsl:variable name="name">
            <xsl:choose>
              <xsl:when test="$id != '' and $identities">
                <xsl:for-each select="$identities">
                  <xsl:sort select="exists(when)" data-type="number" order="ascending"/>
                  <xsl:sort select="z:when(when)" order="ascending"/>
                  <xsl:sort select="z:identity-login(.)" order="ascending"/>
                  <xsl:if test="position() = last()">
                    <xsl:value-of select="z:identity-login(.)"/>
                  </xsl:if>
                </xsl:for-each>
              </xsl:when>
              <xsl:when test="$id = ''">
                <xsl:value-of select="z:recipient-login(who_name)"/>
              </xsl:when>
              <xsl:otherwise>
                <xsl:variable name="known" select="current-group()[not(when) or z:when(when) &lt;= xs:dateTime($today)]/who_name[normalize-space(.) != '']"/>
                <xsl:variable name="github" select="every $f in current-group() satisfies ($f/where[not(v)] = 'github' and not($f/who/v))"/>
                <xsl:variable name="history" select="if ($github and matches($id, '^[1-9][0-9]*$')) then key('named-awards', $id)[z:when(when) &lt;= $since]/who_name else ()"/>
                <xsl:for-each select="if ($known) then $known else $history">
                  <xsl:sort select="z:when(../when)" order="ascending"/>
                  <xsl:if test="position() = last()">
                    <xsl:value-of select="z:recipient-login(.)"/>
                  </xsl:if>
                </xsl:for-each>
              </xsl:otherwise>
            </xsl:choose>
          </xsl:variable>
          <xsl:if test="count($facts[z:same-account(., $source, $id, $name)]) &gt; 0 or z:payable($source, $id, string($name)) != 0">
            <xsl:call-template name="programmer">
              <xsl:with-param name="source" select="$source"/>
              <xsl:with-param name="id" select="$id"/>
              <xsl:with-param name="name" select="$name"/>
            </xsl:call-template>
          </xsl:if>
        </xsl:for-each-group>
      </tbody>
      <tfoot>
        <tr>
          <td>
            <!-- Avatar -->
            <xsl:text> </xsl:text>
          </td>
          <td class="right">
            <!-- Name -->
            <span>
              <xsl:attribute name="title">
                <xsl:text>There are </xsl:text>
                <xsl:copy-of select="count(/fb/f[award])"/>
                <xsl:text> awarding facts in the XML, while </xsl:text>
                <xsl:copy-of select="count($facts)"/>
                <xsl:text> of them count</xsl:text>
              </xsl:attribute>
              <xsl:text>Total</xsl:text>
              <xsl:if test="count($facts) != count(/fb/f[award])">
                <xsl:text> (</xsl:text>
                <xsl:copy-of select="count($facts)"/>
                <xsl:text>/</xsl:text>
                <xsl:copy-of select="count(/fb/f[award])"/>
                <xsl:text>)</xsl:text>
              </xsl:if>
              <xsl:text>:</xsl:text>
            </span>
          </td>
          <xsl:for-each select="1 to $weeks">
            <xsl:variable name="week" select="."/>
            <xsl:copy-of select="z:td-award(xs:integer(sum($facts[z:in-week(z:when(when), $week)]/award)))"/>
          </xsl:for-each>
          <xsl:copy-of select="z:td-award(xs:integer(sum($facts/award)))"/>
          <xsl:if test="$fb/f[what='reconciliation']">
            <td class="right ff">
              <!-- Pay -->
              <xsl:text> </xsl:text>
            </td>
          </xsl:if>
        </tr>
      </tfoot>
    </table>
  </xsl:template>
  <xsl:template name="programmer">
    <xsl:param name="source" select="'github'"/>
    <xsl:param name="id"/>
    <xsl:param name="name"/>
    <xsl:variable name="details" select="concat('details-', generate-id(.))"/>
    <tr>
      <td class="avatar" title="{$id}">
        <xsl:if test="$source = 'github' and string($name) != ''">
          <a href="https://github.com/{$name}">
            <img src="https://github.com/{$name}.png?size=64" width="64" height="64" alt="@{$name}" loading="lazy"/>
          </a>
        </xsl:if>
      </td>
      <td>
        <span class="ff" title="{$id}" id="{$details}-recipient">
          <xsl:choose>
            <xsl:when test="$source != 'github'">
              <xsl:value-of select="concat(if (string($name) != '') then concat('@', $name) else concat('#', $id), ' (', $source, ')')"/>
            </xsl:when>
            <xsl:when test="string($name) != ''">
              <a href="https://github.com/{$name}">
                <xsl:text>@</xsl:text>
                <xsl:value-of select="$name"/>
              </a>
            </xsl:when>
            <xsl:when test="$id != ''">
              <xsl:text>Account #</xsl:text>
              <xsl:value-of select="$id"/>
            </xsl:when>
            <xsl:otherwise>
              <xsl:text>Unknown contributor</xsl:text>
            </xsl:otherwise>
          </xsl:choose>
        </span>
        <xsl:text> (</xsl:text>
        <xsl:variable name="c" select="count($facts[z:same-account(., $source, $id, $name)]/award)"/>
        <a href="#" id="{$details}-count" aria-labelledby="{$details}-count {$details}-recipient" aria-expanded="false" onclick="$('.{$details}').toggle(); this.setAttribute('aria-expanded', this.getAttribute('aria-expanded') !== 'true'); return false;">
          <xsl:value-of select="$c"/>
          <xsl:text> award</xsl:text>
          <xsl:if test="$c != 1">
            <xsl:text>s</xsl:text>
          </xsl:if>
        </a>
        <xsl:text>)</xsl:text>
      </td>
      <xsl:for-each select="1 to $weeks">
        <xsl:variable name="week" select="."/>
        <xsl:copy-of select="z:td-award(xs:integer(sum($facts[z:same-account(., $source, $id, $name) and z:in-week(z:when(when), $week)]/award)))"/>
      </xsl:for-each>
      <xsl:copy-of select="z:td-award(xs:integer(sum($facts[z:same-account(., $source, $id, $name)]/award)))"/>
      <xsl:if test="$fb/f[what='reconciliation']">
        <xsl:copy-of select="z:payables($source, $id, $name)"/>
      </xsl:if>
    </tr>
    <xsl:if test="$fb/f[what='reconciliation' and z:same-account(., $source, $id, $name)]">
      <tr class="sub tablesorter-childRow p-table p_{$name} {$details}" style="display: none;">
        <td>
          <!-- Avatar -->
          <xsl:text> </xsl:text>
        </td>
        <td class="right">
          <!-- Reason -->
          <xsl:text>Payouts:</xsl:text>
        </td>
        <xsl:for-each select="1 to $weeks">
          <xsl:variable name="week" select="."/>
          <td class="right">
            <xsl:choose>
              <xsl:when test="$fb/f[what='reconciliation' and z:same-account(., $source, $id, $name) and z:in-week(z:when(when), $week)]">
                <xsl:for-each select="$fb/f[what='reconciliation' and z:same-account(., $source, $id, $name) and z:in-week(z:when(when), $week)]">
                  <xsl:sort select="z:when(when)"/>
                  <xsl:if test="position() &gt; 1">
                    <br/>
                  </xsl:if>
                  <span>
                    <xsl:attribute name="title">
                      <xsl:choose>
                        <xsl:when test="since">
                          <xsl:text>Since </xsl:text>
                          <xsl:value-of select="z:day(xs:date(z:instant(z:value(since))))"/>
                          <xsl:text> you've accumulated </xsl:text>
                        </xsl:when>
                        <xsl:otherwise>
                          <xsl:text>You've accumulated </xsl:text>
                        </xsl:otherwise>
                      </xsl:choose>
                      <xsl:value-of select="xs:integer(z:value(awarded))"/>
                      <xsl:text> points, a payout of </xsl:text>
                      <xsl:value-of select="xs:integer(z:value(payout))"/>
                      <xsl:text> points has been made on </xsl:text>
                      <xsl:value-of select="z:day(xs:date(z:when(when)))"/>
                      <xsl:text>, making the amount payable equal to </xsl:text>
                      <xsl:value-of select="balance"/>
                    </xsl:attribute>
                    <xsl:value-of select="xs:integer(z:value(payout))"/>
                  </span>
                </xsl:for-each>
              </xsl:when>
              <xsl:otherwise>
                <xsl:text> </xsl:text>
              </xsl:otherwise>
            </xsl:choose>
          </td>
        </xsl:for-each>
        <td>
          <!-- Run -->
          <xsl:text> </xsl:text>
        </td>
        <td>
          <!-- Pay -->
          <xsl:text> </xsl:text>
        </td>
      </tr>
    </xsl:if>
    <xsl:for-each select="$facts[z:same-account(., $source, $id, $name)]">
      <xsl:sort select="z:when(when)"/>
      <xsl:variable name="fact" select="."/>
      <xsl:variable name="item" select="concat($details, '-', position())"/>
      <tr class="sub tablesorter-childRow p-table p_{$name} {$details}" style="display: none;">
        <td>
          <!-- Avatar -->
          <xsl:text> </xsl:text>
        </td>
        <td id="{$item}-reason">
          <xsl:value-of select="why/v, why[not(v)]" separator="; "/>
        </td>
        <xsl:for-each select="1 to $weeks">
          <xsl:variable name="week" select="."/>
          <td class="ff right">
            <xsl:choose>
              <xsl:when test="z:in-week(z:when($fact/when), $week)">
                <xsl:choose>
                  <xsl:when test="$fact/href and starts-with($fact/href, 'https://github.com/')">
                    <a id="{$item}" aria-labelledby="{$item} {$details}-recipient {$item}-reason">
                      <xsl:attribute name="href">
                        <xsl:value-of select="$fact/href"/>
                      </xsl:attribute>
                      <xsl:copy-of select="z:award($fact/award)"/>
                    </a>
                  </xsl:when>
                  <xsl:otherwise>
                    <span title="The award hasn't been published yet">
                      <xsl:copy-of select="z:award($fact/award)"/>
                    </span>
                  </xsl:otherwise>
                </xsl:choose>
              </xsl:when>
              <xsl:otherwise>
                <!-- Empty -->
                <xsl:text> </xsl:text>
              </xsl:otherwise>
            </xsl:choose>
          </td>
        </xsl:for-each>
        <td>
          <!-- Run -->
          <xsl:text> </xsl:text>
        </td>
        <xsl:if test="$fb/f[what='reconciliation']">
          <td>
            <!-- Pay -->
            <xsl:text> </xsl:text>
          </td>
        </xsl:if>
      </tr>
    </xsl:for-each>
  </xsl:template>
</xsl:stylesheet>
