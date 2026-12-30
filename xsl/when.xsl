<?xml version="1.0" encoding="UTF-8"?>
<!--
* SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
* SPDX-License-Identifier: MIT
-->
<xsl:stylesheet xmlns:xsl="http://www.w3.org/1999/XSL/Transform" xmlns:xs="http://www.w3.org/2001/XMLSchema" xmlns:z="https://www.zerocracy.com" version="2.0" exclude-result-prefixes="xs z">
  <xsl:function name="z:instant" as="xs:dateTime?">
    <xsl:param name="value" as="xs:string?"/>
    <xsl:choose>
      <!-- Factbase::ToJSON uses Ruby's UTC time representation. -->
      <xsl:when test="ends-with($value, ' UTC') and matches($value, '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} UTC$')">
        <xsl:sequence select="xs:dateTime(concat(substring($value, 1, 10), 'T', substring($value, 12, 8), 'Z'))"/>
      </xsl:when>
      <xsl:when test="not(contains($value, 'T')) and $value castable as xs:date">
        <xsl:variable name="day" select="xs:date($value)"/>
        <xsl:sequence select="xs:dateTime(if (exists(timezone-from-date($day))) then $day else adjust-date-to-timezone($day, xs:dayTimeDuration('PT0H')))"/>
      </xsl:when>
      <xsl:otherwise>
        <xsl:sequence select="if (empty($value) or $value castable as xs:dateTime) then xs:dateTime($value) else z:imported-instant($value)"/>
      </xsl:otherwise>
    </xsl:choose>
  </xsl:function>
  <xsl:function name="z:when" as="xs:dateTime?">
    <!--
    Reads the moment of a fact out of its "when" property. A property of a
    fact is a set of values, so it may hold more than one, and the XML then
    carries them as "v" children instead of as text. The earliest of them is
    the answer, so that a fact written twice still lands in one place instead
    of taking the whole page down with a type error. A fact with no "when"
    at all answers with nothing, the way reading the property directly did.
    As with the action input for today, a timestamp without a zone is UTC.
    -->
    <xsl:param name="w" as="element()*"/>
    <xsl:variable name="times" as="xs:dateTime*" select="for $v in ($w/v, $w[not(v)]) return z:instant($v)"/>
    <xsl:sequence select="min(for $t in $times return if (exists(timezone-from-dateTime($t))) then $t else adjust-dateTime-to-timezone($t, xs:dayTimeDuration('PT0S')))"/>
  </xsl:function>
  <xsl:function name="z:imported-instant" as="xs:dateTime">
    <!-- Imported ISO strings may use +0530 or +05 where XML Schema requires +05:30 or +05:00. -->
    <xsl:param name="value" as="xs:string"/>
    <xsl:variable name="stamp" select="upper-case(normalize-space($value))"/>
    <xsl:variable name="offset" select="replace($stamp, '(T.*[+-]\d{2})(\d{2})$', '$1:$2')"/>
    <xsl:sequence select="xs:dateTime(replace($offset, '(T.*[+-]\d{2})$', '$1:00'))"/>
  </xsl:function>
  <xsl:function name="z:day" as="xs:string">
    <!--
    Prints a date the way a reader expects to see it. An xs:date keeps the
    timezone of the xs:dateTime it came from, and a UTC one serialises with a
    "Z" on the end, which is right for a machine and wrong on a page. The
    picture never emits a timezone, so what comes out is just the day.
    -->
    <xsl:param name="d" as="xs:date"/>
    <xsl:sequence select="format-date($d, '[Y0001]-[M01]-[D01]')"/>
  </xsl:function>
</xsl:stylesheet>
